#!/bin/bash
# Mac で動かす：イメージを作って ECR に送り、EC2 でアプリを起動し直す（docs/deploy-aws.md の 8章）
# 使い方：リポジトリのルートで bash infra/scripts/deploy.sh
# 前もって：aws login、Docker Desktop の起動、EC2 の起動、Parameter Store への接続情報の登録
set -euo pipefail

cd "$(dirname "$0")/../.."          # リポジトリのルート
# ECR の URL（〈アカウント ID〉.dkr.ecr.〈リージョン〉.amazonaws.com/〈名前〉）は Terraform の出力から読む。
# .tf と値を二重に持たないため、またアカウント ID をリポジトリに書かないため。リージョンも URL から求める
REPO=$(terraform -chdir=infra output -raw ecr_repository_url)
REGION=${REPO#*.dkr.ecr.}
REGION=${REGION%%.*}
TAG=$(git rev-parse --short HEAD)   # どのコミットから作ったか分かるように、コミットの ID もタグに付ける
INSTANCE_ID=$(terraform -chdir=infra output -raw instance_id)

# 1. イメージを作る（t4g の EC2 は ARM なので、ARM 用で作る）
docker build --platform linux/arm64 -t "${REPO}:${TAG}" -t "${REPO}:latest" .

# 2. ECR に送る（zsh では $REPO:latest の :l が別の意味になるので、${REPO} と書く）
aws ecr get-login-password --region "$REGION" | docker login --username AWS --password-stdin "${REPO%/*}"
docker push "${REPO}:${TAG}"
docker push "${REPO}:latest"

# 3. EC2 で start-app.sh を実行する（Run Command。SSH は使わない）
#    start-app.sh には ECR の URL を書いていないので、先頭に REPO=… の1行を足して送る
PARAMS=$(python3 -c 'import json,sys; print(json.dumps({"commands": ["REPO=" + sys.argv[1]] + sys.stdin.read().splitlines()}))' "$REPO" < infra/scripts/start-app.sh)
CMD_ID=$(aws ssm send-command --region "$REGION" --instance-ids "$INSTANCE_ID" \
  --document-name AWS-RunShellScript --comment "deploy ${TAG}" \
  --parameters "$PARAMS" --query Command.CommandId --output text)
aws ssm wait command-executed --region "$REGION" --command-id "$CMD_ID" --instance-id "$INSTANCE_ID" || true
aws ssm get-command-invocation --region "$REGION" --command-id "$CMD_ID" --instance-id "$INSTANCE_ID" \
  --query '[Status,StandardOutputContent,StandardErrorContent]' --output text

IP=$(aws ec2 describe-instances --region "$REGION" --instance-ids "$INSTANCE_ID" \
  --query 'Reservations[0].Instances[0].PublicIpAddress' --output text)
echo "起動まで1分ほど待ってから、http://${IP}:8080 を開いてください"
