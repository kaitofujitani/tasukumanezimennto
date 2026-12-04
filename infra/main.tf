# Terraform と AWS プロバイダーの設定（docs/infra.md）
# AWS へのログインは aws login で済ませておく（同 6章）。このファイルに認証情報は書かない

terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # state（作ったものの記録）は、しばらくこのフォルダの terraform.tfstate に置く。
  # 秘密の値がそのまま入るので Git には入れない（.gitignore で除外している）
}

provider "aws" {
  region = var.region

  # Terraform で作るものすべてに付けるタグ。コンソールで見たときに、何のためのものか分かるようにする
  default_tags {
    tags = {
      Project   = "taskboard"
      ManagedBy = "terraform"
    }
  }
}
