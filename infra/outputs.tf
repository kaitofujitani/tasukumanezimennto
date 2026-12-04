# terraform apply のあとに表示する値（terraform output でも見られる）

output "instance_id" {
  description = "EC2 の ID。Session Manager で中に入るときや、止める・起動するときに使う"
  value       = aws_instance.app.id
}

output "app_url" {
  description = "アプリの URL（CloudFront・HTTPS）。家の IP（allowed_cidr）からだけ開ける"
  value       = "https://${aws_cloudfront_distribution.app.domain_name}"
}

output "public_ip" {
  description = "EC2 の公開 IP アドレス（止めて起動し直すと変わる。ブラウザからは直接つなげない）"
  value       = aws_instance.app.public_ip
}

output "ssm_command" {
  description = "EC2 の中に入るコマンド（Session Manager。パソコンに session-manager-plugin が必要）"
  value       = "aws ssm start-session --target ${aws_instance.app.id} --region ${var.region}"
}

output "ecr_repository_url" {
  description = "イメージの置き場所（ECR）の URL。docker push の宛先になる"
  value       = aws_ecr_repository.app.repository_url
}
