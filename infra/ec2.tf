# EC2：アプリを動かす仮想サーバー（docs/deploy-aws.md の 6章）
# 作ってから消すまで料金がかかる（t4g.micro・公開 IP・ディスクで月約12〜13ドル。クレジットから引かれる）。
# 使わないときは止めると、サーバーと公開 IP の料金はかからない（ディスクの料金だけ残る）

# セキュリティグループ：EC2 のファイアウォール
# 段階1では、外からの通信は1つも受けない（SSH の 22 番も開けない）。中に入るのは Session Manager を使う。
# アプリを動かす段階で、必要なポートだけを開ける
resource "aws_security_group" "app" {
  name        = "${var.project}-app"
  description = "EC2 for ${var.project}. No inbound in stage 1."
  vpc_id      = aws_vpc.main.id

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
