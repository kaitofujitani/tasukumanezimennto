# ネットワーク：VPC とパブリックサブネット（docs/deploy-aws.md の 6章）
# 料金を抑えるため、サブネットはパブリック1つだけにする。
# プライベートサブネットと NAT Gateway（月約32ドル）は作らない

# VPC：AWS の中に作る、自分専用のネットワーク
resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16" # このネットワークで使う IP アドレスの範囲（10.0.0.0〜10.0.255.255）
  enable_dns_support   = true
  enable_dns_hostnames = true # EC2 に名前（ホスト名）を付ける。Session Manager などで使う

  tags = {
    Name = "${var.project}-vpc"
  }
}

# インターネットゲートウェイ：VPC とインターネットをつなぐ出入口
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.project}-igw"
  }
}

# 使えるアベイラビリティーゾーン（データセンターのまとまり）の一覧。最初の1つを使う
data "aws_availability_zones" "available" {
  state = "available"
}

# パブリックサブネット：インターネットと直接やりとりできる区画。EC2 をここに置く
resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.1.0/24" # VPC の範囲の一部（10.0.1.0〜10.0.1.255）
  availability_zone       = data.aws_availability_zones.available.names[0]
  map_public_ip_on_launch = true # ここで起動した EC2 に公開 IP を付ける（NAT Gateway なしでインターネットに出るため）

  tags = {
    Name = "${var.project}-public"
  }
}

# ルートテーブル：通信の行き先の決まり。VPC の外あて（0.0.0.0/0）はインターネットゲートウェイへ送る
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = {
    Name = "${var.project}-public"
  }
}

# パブリックサブネットに、上のルートテーブルを使わせる
resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}
