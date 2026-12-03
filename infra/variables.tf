# 外から渡す値（docs/deploy-aws.md の 6.3）
# 秘密の値は .tf ファイルにも tfvars にも書かず、実行するときに環境変数で渡す
#   export TF_VAR_db_password='…'
#   export TF_VAR_app_password='…'

variable "region" {
  description = "使うリージョン。新しいしくみのアカウントは使えるリージョンが決まっていることがある（このプロジェクトはシドニー）"
  type        = string
  default     = "ap-southeast-2"
}

variable "service_name" {
  description = "Lightsail のコンテナサービスの名前。公開 URL の先頭にもなる"
  type        = string
  default     = "taskboard"
}

variable "power" {
  description = "コンテナサービスの大きさ。nano（512MB・月約7ドル）で起動しないときは micro（1GB・月約10ドル）にする"
  type        = string
  default     = "nano"

  validation {
    condition     = contains(["nano", "micro", "small"], var.power)
    error_message = "power は nano・micro・small のどれかにしてください（大きいほど料金が高い）。"
  }
}

variable "image" {
  description = <<-EOT
    動かすイメージ。aws lightsail push-container-image のあとに表示される名前（例：:taskboard.app.1）。
    空のときはコンテナサービスだけを作り、イメージは起動しない（最初の1回、イメージを送る前に使う）
  EOT
  type        = string
  default     = ""
}

variable "db_url" {
  description = "Neon の接続先。jdbc:postgresql://<ホスト名>/<データベース名>?sslmode=require（docs/deploy.md の 2章）"
  type        = string
  default     = ""
}

variable "db_username" {
  description = "Neon のユーザー名"
  type        = string
  default     = ""
}

variable "db_password" {
  description = "Neon のパスワード（秘密。TF_VAR_db_password で渡す）"
  type        = string
  default     = ""
  sensitive   = true
}

variable "app_password" {
  description = "ログインのパスワード（秘密。TF_VAR_app_password で渡す）"
  type        = string
  default     = ""
  sensitive   = true
}
