#!/bin/bash
# EC2 の中で root として動かす：アプリのイメージを取ってきて、起動し直す（docs/infra.md）
# deploy.sh が Run Command（aws ssm send-command）で、先頭に REPO=〈ECR の URL〉を足して送って実行する。
# 手で動かすときは EC2 の中で sudo REPO=〈ECR の URL〉 bash start-app.sh（URL は Mac で terraform -chdir=infra output ecr_repository_url）
# 接続情報は Parameter Store（/taskboard/…、SecureString）から読む。値はログに出さない（set -x を使わない）
set -euo pipefail

REPO=${REPO:?REPO（ECR の URL）を渡してください。deploy.sh から実行すると自動で渡されます}
REGION=${REPO#*.dkr.ecr.}   # URL の「〈アカウント ID〉.dkr.ecr.〈リージョン〉.amazonaws.com/…」からリージョンを取り出す
REGION=${REGION%%.*}
ENV_FILE=/etc/taskboard.env

param() {
  aws ssm get-parameter --region "$REGION" --name "/taskboard/$1" --with-decryption \
    --query Parameter.Value --output text
}

# 1. 接続情報を読み、root だけが読めるファイルに書く（docker の --env-file で渡す）
umask 077
{
  echo "DB_URL=jdbc:postgresql://$(param DB_HOST)/$(param DB_NAME)?sslmode=require"
  echo "DB_USERNAME=$(param DB_USERNAME)"
  echo "DB_PASSWORD=$(param DB_PASSWORD)"
  echo "APP_PASSWORD=$(param APP_PASSWORD)"
  # メモリが 1GB しかないので、Java が使うメモリの上限を決める（Render のときと同じ）
  echo "JAVA_TOOL_OPTIONS=-XX:MaxRAMPercentage=75"
  # CloudFront が付けて送るヘッダー CloudFront-Forwarded-Proto（https）を見て、HTTPS で来たと判断させる（Cookie に Secure が付く）。
  # CloudFront は X-Forwarded-Proto を送らないので、見るヘッダーの名前を変える。
  # Tomcat は標準では社内向けの IP からの値しか信じないが、CloudFront の IP は公開の IP なので、すべて信じる設定にする。
  # 8080 番にはセキュリティグループで CloudFront からしかつなげないので、ほかの人が値をごまかすことはできない
  echo "SERVER_TOMCAT_REMOTEIP_PROTOCOLHEADER=CloudFront-Forwarded-Proto"
  echo "SERVER_TOMCAT_REMOTEIP_INTERNALPROXIES=.*"
} > "$ENV_FILE.tmp"
mv "$ENV_FILE.tmp" "$ENV_FILE"
echo "接続情報を $ENV_FILE に書きました"

# 2. ECR にログインして、最新のイメージを取ってくる
aws ecr get-login-password --region "$REGION" | docker login --username AWS --password-stdin "${REPO%/*}"
docker pull "${REPO}:latest"

# 3. 動いているアプリを止めて、新しいイメージで起動する
#    --restart unless-stopped：EC2 を起動し直したときも、アプリが自動で起動する
docker rm -f taskboard 2>/dev/null || true
docker run -d --name taskboard --restart unless-stopped -p 8080:8080 --env-file "$ENV_FILE" "${REPO}:latest"

# 4. 使わなくなった古いイメージを消す（ディスクが 8GB しかないため）
docker image prune -f

echo "起動しました。ログは docker logs taskboard で見られます"
