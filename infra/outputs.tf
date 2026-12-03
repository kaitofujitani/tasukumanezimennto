# terraform apply のあとに表示する値（terraform output でも見られる）

output "url" {
  description = "公開 URL。イメージが起動すると、ここでアプリが開ける"
  value       = aws_lightsail_container_service.app.url
}

output "service_name" {
  description = "コンテナサービスの名前。aws lightsail push-container-image の --service-name に使う"
  value       = aws_lightsail_container_service.app.name
}
