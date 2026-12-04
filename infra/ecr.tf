# ECR：アプリの Docker イメージの置き場所（docs/deploy-aws.md の 8章・段階3）
# Mac で作ったイメージをここに push し、EC2 で pull して動かす。
# 料金は保存しているイメージの大きさの分だけ（1GB で月0.1ドル）。古いイメージは自動で消して、最新の3つだけ残す
resource "aws_ecr_repository" "app" {
  name                 = var.project
  image_tag_mutability = "MUTABLE" # 同じタグ（latest）で上書きできるようにする

  # push したときに、イメージの中のソフトに知られた脆弱性がないかを調べる（無料の基本スキャン）
  image_scanning_configuration {
    scan_on_push = true
  }

  # terraform destroy のとき、イメージが残っていてもリポジトリごと消せるようにする（学習用の環境のため）
  force_delete = true
}

resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep the latest 3 images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 3
      }
      action = { type = "expire" }
    }]
  })
}
