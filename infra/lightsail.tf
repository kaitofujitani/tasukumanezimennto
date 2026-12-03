# アプリを動かす場所：Lightsail のコンテナサービス（docs/deploy-aws.md の 2章・6.2）
# 作ってから消すまで、使っていなくても料金がかかる（nano で月約7ドル）

resource "aws_lightsail_container_service" "app" {
  name  = var.service_name
  power = var.power
  scale = 1 # 動かす台数。1人で使うアプリなので1台
}

# コンテナサービスの上で動かすイメージと設定。
# イメージはコンテナサービスができてからでないと送れないので、image が空のあいだは作らない
resource "aws_lightsail_container_service_deployment_version" "app" {
  count = var.image == "" ? 0 : 1

  service_name = aws_lightsail_container_service.app.name

  container {
    container_name = "app"
    image          = var.image

    ports = {
      "8080" = "HTTP"
    }

    # アプリに渡す環境変数。Render のときと同じ（docs/deploy.md の 3章）
    environment = {
      PORT              = "8080"
      DB_URL            = var.db_url
      DB_USERNAME       = var.db_username
      DB_PASSWORD       = var.db_password
      APP_PASSWORD      = var.app_password
      JAVA_TOOL_OPTIONS = "-XX:MaxRAMPercentage=75" # 少ないメモリでも動くよう、Java が使うメモリの上限を決める
    }
  }

  # インターネットから受ける入口。Lightsail が HTTPS を受けて、コンテナの 8080 に渡す
  public_endpoint {
    container_name = "app"
    container_port = 8080

    # 生きているかの確認。/ は画面の index.html を返す（/api/ はログインしていないと 401 になるので使わない）
    # Java は起動に時間がかかるので、間隔と失敗の回数に余裕を持たせる
    health_check {
      path                = "/"
      success_codes       = "200-299"
      interval_seconds    = 20
      timeout_seconds     = 5
      healthy_threshold   = 2
      unhealthy_threshold = 5
    }
  }

  lifecycle {
    # イメージを起動する前に、必要な値が渡されているかを確かめる（渡し忘れるとアプリが起動しない）
    precondition {
      condition     = var.db_url != "" && var.db_username != "" && var.db_password != "" && var.app_password != ""
      error_message = "db_url・db_username・db_password・app_password を渡してください（例：export TF_VAR_app_password='…'）。"
    }
  }
}
