# 外から渡す値（docs/deploy-aws.md の 6章）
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

variable "instance_type" {
  description = "EC2 の大きさ。t4g.micro（ARM・メモリ 1GB）が、このアプリを動かせる中でいちばん安い"
  type        = string
  default     = "t4g.micro"

  validation {
    condition     = contains(["t4g.micro", "t4g.small"], var.instance_type)
    error_message = "instance_type は t4g.micro か t4g.small にしてください（大きいほど料金が高い。t4g は ARM なので、AMI も ARM 用を使っている）。"
  }
}
