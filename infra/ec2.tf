# EC2：アプリを動かす仮想サーバー（docs/infra.md）
# 作ってから消すまで料金がかかる（t4g.micro・公開 IP・ディスクで月約12〜13ドル。クレジットから引かれる）。
# 使わないときは止めると、サーバーと公開 IP の料金はかからない（ディスクの料金だけ残る）

# セキュリティグループ：EC2 のファイアウォール
# 外からの通信は、CloudFront から 8080 番への通信だけを受ける（段階4）。ブラウザは CloudFront を通して HTTPS で開く。
# HTTP で EC2 に直接つなぐ道はふさぐ。家の IP 以外を断るのは CloudFront Function（cloudfront.tf）で行う。
# 画面（React）とサーバー（Spring Boot）は1つの jar にまとめて 8080 番で配信するので、開けるのは 8080 だけでよい
# （開発用の 5173 番は本番では使わない）。SSH の 22 番は開けず、中に入るのは Session Manager を使う。
# CloudFront が EC2 につなぐときに使う IP の一覧（AWS が管理していて、自動で更新される）
data "aws_ec2_managed_prefix_list" "cloudfront" {
  name = "com.amazonaws.global.cloudfront.origin-facing"
}

resource "aws_security_group" "app" {
  name = "${var.project}-app"
  # 説明を変えるとセキュリティグループが作り直しになり、EC2 についたまま消せずに止まるので、作ったときのままにする
  description = "EC2 for ${var.project}. Allow 8080 from my IP only."
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "App (frontend and API) from CloudFront"
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    prefix_list_ids = [data.aws_ec2_managed_prefix_list.cloudfront.id]
  }

  # 外への通信はすべて許可する（ソフトのインストール、Session Manager、Neon への接続に使う）
  egress {
    description = "All outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project}-app"
  }
}

# Session Manager で中に入るための権限（IAM ロール）
# EC2 に「Systems Manager とやりとりしてよい」という権限だけを与える（最小権限）
resource "aws_iam_role" "ec2" {
  name = "${var.project}-ec2"

  # このロールを使えるのは EC2 だけ
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.ec2.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# ECR からイメージを読む（pull する）権限。書き込み（push）はできない
# なお、Parameter Store の値を読む権限（ssm:GetParameters）は、上の AmazonSSMManagedInstanceCore に入っている
resource "aws_iam_role_policy_attachment" "ecr_read" {
  role       = aws_iam_role.ec2.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
}

# EC2 にロールを渡すための入れ物
resource "aws_iam_instance_profile" "ec2" {
  name = "${var.project}-ec2"
  role = aws_iam_role.ec2.name
}

# OS のイメージ（AMI）：Amazon Linux 2023 の ARM 用の最新版。
# AWS が公開している「最新版の ID」を Systems Manager のパラメーターから読む
data "aws_ssm_parameter" "al2023_arm64" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-arm64"
}

resource "aws_instance" "app" {
  ami                    = data.aws_ssm_parameter.al2023_arm64.insecure_value # AMI の ID は秘密ではないので、plan で見えるようにする
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.app.id]
  iam_instance_profile   = aws_iam_instance_profile.ec2.name

  # 起動したときに1回だけ実行する準備
  # - Docker を入れて起動する（アプリは Docker のイメージで動かす予定）
  # - メモリが 1GB と少ないので、足りないときに使う予備（スワップ 1GB）を作る
  user_data = <<-EOT
    #!/bin/bash
    set -eux
    dnf install -y docker
    systemctl enable --now docker
    usermod -aG docker ec2-user
    fallocate -l 1G /swapfile
    chmod 600 /swapfile
    mkswap /swapfile
    swapon /swapfile
    echo '/swapfile none swap defaults 0 0' >> /etc/fstab
  EOT

  # ディスク：8GB（gp3）。中身は暗号化する
  root_block_device {
    volume_size = 8
    volume_type = "gp3"
    encrypted   = true
  }

  # サーバーの情報を読む仕組み（メタデータ）は、より安全な IMDSv2 だけを使う
  metadata_options {
    http_tokens = "required"
  }

  tags = {
    Name = "${var.project}-app"
  }

  lifecycle {
    # 新しい AMI が出るたびに EC2 が作り直されないようにする（作り直したいときは terraform apply -replace を使う）
    ignore_changes = [ami]
  }
}
