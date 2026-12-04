# 外から渡す値（docs/infra.md）
# 段階1（EC2 まで）で使うものだけを置く。データベースやアプリの値は、その段階で足す

variable "region" {
  description = "使うリージョン。新しいしくみのアカウントは使えるリージョンが決まっている（このプロジェクトはシドニー。東京は使えない）"
  type        = string
  default     = "ap-southeast-2"
}

variable "project" {
  description = "作るものの名前の先頭に付ける文字。コンソールで見たときに、このアプリのものだと分かるようにする"
  type        = string
  default     = "taskboard"
}

variable "allowed_cidr" {
  description = "アプリを開いてよい IP（CloudFront Function で、これ以外からの通信を断る）。自分の PC の公開 IPv4 に /32 を付けて渡す（例：203.0.113.5/32）。値は infra/terraform.tfvars に書く（Git には入れない）"
  type        = string

  validation {
    condition     = can(cidrhost(var.allowed_cidr, 0)) && var.allowed_cidr != "0.0.0.0/0"
    error_message = "allowed_cidr は「203.0.113.5/32」のような形で、自分の IP を指定してください（0.0.0.0/0 はだれからでも通信できてしまうので使えません）。"
  }
}

variable "instance_type" {
  description = "EC2 の大きさ。t4g.micro（ARM・メモリ 1GB）が、このアプリを動かせる中でいちばん安い"
  type        = string
  default     = "t4g.micro"

  validation {
    condition     = contains(["t4g.micro", "t4g.small"], var.instance_type)
    error_message = "instance_type は t4g.micro か t4g.small にしてください（大きいほど料金が高い。t4g は ARM なので、AMI も ARM 用を使っている）。"
  }
}
