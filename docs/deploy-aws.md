# AWS 公開手順書：タスク管理アプリ（カンバンボード）

このアプリを **AWS** に公開するための手順と、その解説をまとめた資料です。AWS のマネジメントコンソール（ブラウザの管理画面）を手で操作するのではなく、**AWS CLI** と **Terraform** を使い、コマンドを AI（Claude Code）に実行させて公開します。

AWS・Terraform・IaC を初めて使う人が読むことを前提に、言葉の意味から説明しています。

> 状態：**計画**（2026-12-03 作成。同日、Lightsail を使う計画から、VPC と EC2 を段階的に作る計画に変更）。まだ AWS に公開はしていません。Terraform のコードは `infra/` に段階ごとに足していきます。今の公開先は Render と Neon です（[公開手順書](deploy.md)）。

---

## 1. まず知っておく言葉

| 言葉 | 意味 |
|---|---|
| **AWS**（Amazon Web Services） | Amazon のクラウドサービス。サーバー・データベース・ストレージなどを、使った分だけ料金を払って借りられる |
| **リージョン** | AWS のデータセンターがある地域。東京（`ap-northeast-1`）・シドニー（`ap-southeast-2`）など。作ったものは、選んだリージョンに置かれる |
| **マネジメントコンソール** | ブラウザで AWS を操作する管理画面。分かりやすいが、手で操作した内容は記録に残らず、同じ操作を正確にやり直すのが難しい |
| **AWS CLI** | AWS をコマンドで操作する道具（Command Line Interface）。`aws sts get-caller-identity` のように打つ。コマンドは文字なので、AI に実行させたり、手順として残したりしやすい |
| **認証情報** | 「だれが操作しているか」を AWS に伝える情報。CLI を使う前に設定する（5章） |
| **IaC**（Infrastructure as Code） | サーバーなどの構成（インフラ）を、コード（文章）で書いて管理する考え方。コードを見れば何があるか分かり、Git で変更の履歴を残せ、同じ構成を何度でも作り直せる |
| **Terraform** | IaC の代表的な道具。「こういう状態にしたい」という完成形を `.tf` ファイルに書くと、今の状態との差を調べて、足りないものを作り、変わったものを直す |
| **state**（ステート） | Terraform が「自分が何を作ったか」を覚えておくファイル（`terraform.tfstate`）。**パスワードなどの秘密の値もそのまま入る**ので、Git には入れない |
| **VPC** | AWS の中に作る、自分専用のネットワーク。家の LAN のようなもの |
| **サブネット** | VPC の中を区切った区画。インターネットと直接やりとりできる「パブリックサブネット」と、できない「プライベートサブネット」がある |
| **インターネットゲートウェイ** | VPC とインターネットをつなぐ出入口 |
| **NAT Gateway** | プライベートサブネットからインターネットに出るための中継。**月約32ドルかかる**ので、今回は使わない |
| **セキュリティグループ** | EC2 のファイアウォール。どこからの、どのポートへの通信を受けるかを決める |
| **EC2** | AWS の仮想サーバー。今回はここでアプリを動かす |
| **AMI** | EC2 の OS のイメージ。今回は Amazon Linux 2023 を使う |
| **Session Manager** | SSH の鍵を使わずに、EC2 の中に入れる仕組み。22番ポートを開けずに済むので安全 |
| **IAM** | AWS の「だれが何をできるか」（権限）を管理する仕組み。必要な権限だけを与える「**最小権限**」が基本 |
| **コンテナ / Docker** | アプリを、動かすのに必要なもの（Java など）ごと1つの箱（イメージ）にまとめる仕組み。このリポジトリのルートの `Dockerfile` で、画面とサーバーを1つのイメージにしている |

### Terraform の基本のコマンド

| コマンド | すること |
|---|---|
| `terraform init` | 準備。AWS とやりとりするための部品（プロバイダー）をダウンロードする。最初に1回 |
| `terraform plan` | **何が作られ・変わり・消えるかを表示するだけ**（まだ何もしない）。実行前に必ず読む |
| `terraform apply` | plan の内容を実際に行う。`yes` と入力するまで実行されない |
| `terraform destroy` | Terraform で作ったものをすべて消す。料金を止めたいときに使う |

---

## 2. 構成と、選んだ理由

### 2.1 構成（すべての段階が終わったとき）

```mermaid
flowchart LR
  B[ブラウザ<br>PC・スマホ] -- "インターネット" --> IGW[インターネット<br>ゲートウェイ]
  subgraph AWS["AWS（シドニー）"]
    subgraph VPC["VPC 10.0.0.0/16"]
      subgraph PUB["パブリックサブネット 10.0.1.0/24"]
        EC2[EC2 t4g.micro<br>Docker で動かす<br>画面＋サーバー]
      end
    end
    IGW --> EC2
  end
  EC2 -- "DB_URL などの<br>環境変数で接続" --> N[(Neon<br>PostgreSQL<br>今のものをそのまま使う)]
  P[開発する人のパソコン<br>Claude Code] -- "AWS CLI・Terraform<br>Session Manager" --> AWS
```

- **画面とサーバーは同じ EC2 で動かす**。今と同じ `Dockerfile` で、画面を Spring Boot の jar に入れた1つのイメージにしているので、そのまま使える。画面を S3・CloudFront に分けて置く方法もあるが、作るものが増えるので、まずはいちばん簡単な形にする
- **データベースは、今の Neon をそのまま使う**（AWS に RDS は作らない）
- **サブネットはパブリック1つだけ**。プライベートサブネットと NAT Gateway は作らない
- 公開の仕上げ（HTTPS など）は、段階4で決める（3章）

### 2.2 比べたもの

| 候補 | 月額の目安 | 良い点 | 採用しなかった理由 |
|---|---|---|---|
| **VPC ＋ EC2（パブリックサブネット1つ）＋ Neon** | 約12〜13ドル | AWS の基本（VPC・サブネット・EC2・セキュリティグループ・IAM）を学べる。講義の内容とそろう。料金のかかる部品を入れていない | （採用） |
| Lightsail コンテナサービス（Nano） | 約7ドル | 料金が定額。HTTPS の URL が最初から付き、作るものが少ない | 最初はこれを選んだが、講義に合わせて VPC と EC2 を学ぶために変えた |
| VPC ＋ ECS（Fargate）＋ ECR ＋ ALB ＋ RDS ＋ S3・CloudFront ＋ NAT Gateway | 約70ドル〜 | 実際の会社のサービスに近い本格的な構成 | 支出上限（20ドル）を大きく超える。1人で使う学習用のアプリには重すぎる |
| App Runner | — | コンテナを渡すだけで公開できる | 2026年4月30日から、新しい利用者は使えない |
| RDS（AWS の PostgreSQL） | 約15ドル〜 | すべて AWS にそろう | 料金がかかり、上限に近づく。Neon は無料で、今のデータもそのまま使える |

- 料金は 2026年12月時点で調べた目安です。EC2（t4g.micro）約8ドル、公開 IP アドレス約3.6ドル、ディスク（8GB）約1ドル
- このアカウントは新しい料金のしくみで作られていて、「EC2 が12か月無料」の特典はありません。代わりに、もらった**クレジットから料金が引かれる**ので、クレジットが残っているあいだは実際の支払いはありません（2026-12-03 時点の残りは約120ドル。`aws freetier get-account-plan-state --region us-east-1` で確かめられる）
- 使わないときに EC2 を止めると、サーバーと公開 IP の料金はかからない（ディスクの料金だけ残る）

### 2.3 リージョン

- 新しいしくみで作った AWS アカウント（Builder ID でログインするもの）は、**使えるリージョンが1つに決められている**ことがあります。このプロジェクトのアカウントは**シドニー（`ap-southeast-2`）だけ**が使え、東京（`ap-northeast-1`）は AWS 側のルール（サービスコントロールポリシー）で禁止されていました（2026-12-03 に確認）
- 日本からシドニーまでは、通信のたびに0.1秒ほどの待ち時間が加わりますが、1人で使うアプリなら気になりません
- Neon は今シンガポールにあります。表示が遅いと感じたら、Neon の新しいプロジェクトをシドニーに作って引っ越すことを検討します（あとで決める）

---

## 3. 段階に分けて進める

一気にすべてを作ると、うまく動かないときに、どこが悪いのか分からなくなります。そこで、**1段ずつ作って、動くことを確かめてから次に進みます**。

| 段階 | 作るもの・すること | 確かめること | 状態 |
|---|---|---|---|
| **1** | VPC・パブリックサブネット・インターネットゲートウェイ・ルートテーブル・セキュリティグループ（自分の PC から 8080 番だけ受ける）・Session Manager 用の IAM ロール・**EC2 1台** | EC2 が起動し、Session Manager で中に入れる。Docker が動いている | **完了**（2026-12-03。7章） |
| 2 | データベースの準備。AWS には作らず、**Neon** を使う | EC2 から Neon につながる | これから |
| 3 | アプリのイメージを EC2 に届けて動かす（8080 番は段階1で自分の PC にだけ開けてある） | 自分の PC のブラウザでアプリの画面が開ける | これから |
| 4 | 公開の仕上げ（HTTPS など） | ログインして、タスクの操作ができる | これから |

- 段階2〜4の詳しい手順は、その段階に進むときに、この資料に書き足す
- それぞれの段階は、別の Issue と PR で行う

---

## 4. ツールを入れる（最初の1回だけ）

Mac で Homebrew を使う場合です。

```bash
brew install awscli                       # AWS CLI
brew tap hashicorp/tap
brew install hashicorp/tap/terraform      # Terraform
brew install --cask session-manager-plugin  # Session Manager で EC2 の中に入るための追加の道具（段階1の確認で使う）
```

入ったかどうかを確かめます。

```bash
aws --version         # aws-cli/2.32.0 以上なら、5.2 の aws login が使える
terraform -version
session-manager-plugin --version
docker --version      # 段階3でイメージを作るときに、Docker Desktop を起動しておく
```

---

## 5. AWS アカウントとの認証設定

### 5.1 考え方

CLI や Terraform が AWS を操作するには、「だれが操作しているか」を証明する**認証情報**が必要です。方法は2つあります。

| 方法 | 仕組み | 安全さ |
|---|---|---|
| **A. `aws login`（おすすめ）** | ブラウザでいつもどおり AWS にログインすると、CLI に**短い時間だけ使える**認証情報が渡される。15分ごとに自動で更新され、パソコンに長く使えるキーは残らない | 高い。キーが漏れる心配がほとんどない |
| B. IAM ユーザーのアクセスキー | IAM ユーザーを作り、アクセスキー（ID とシークレット）を発行してパソコンに保存する | 低め。キーが漏れると、だれでもそのユーザーとして操作できてしまう（MFA でも防げない） |

まず A を試し、使えなかったときだけ B にします。AWS もコンソールでアクセスキーを作るときに、「推奨された代替案」として `aws login` を案内しています。

### 5.2 方法 A：`aws login`

```bash
aws configure set region ap-southeast-2   # 使うリージョンを先に決めておく
aws login
```

1. ブラウザが開くので、いつものメールアドレスでログインする（MFA も求められる）
2. 「どのアカウントで使うか」を選ぶ画面が出るので、プロジェクト（例：Golden Hour Code）を選ぶ
3. 終わったら `aws logout` で認証情報を消せる。時間がたって切れたら、もう一度 `aws login` を実行する

> **確かめた結果（2026-12-03）**：新しいしくみ（Builder ID）でログインするこのプロジェクトのアカウントでも、`aws login` は使えました。認証後の `aws sts get-caller-identity` の `"Arn"` は `assumed-role/AccountFullAccessRole/…` で、ルートユーザーではありません。ただし**アカウントのすべてを操作できる強い権限**なので、10章の決まりを守って使います。

### 5.3 方法 B：IAM ユーザーのアクセスキー（A が使えないとき）

新しいしくみのアカウントでは、IAM ユーザーは「**プログラムからのアクセス専用**」とされています（コンソールにはログインできない）。CLI や Terraform から使うのは、まさにこの用途です。

1. マネジメントコンソールで IAM を開き、「ユーザーの作成」でユーザーを作る（例：`terraform-taskboard`）
2. 権限（ポリシー）は、必要なものだけを付ける（最小権限）
3. 作ったユーザーの「セキュリティ認証情報」で、アクセスキーを作る（用途は「コマンドラインインターフェイス (CLI)」）
4. 表示されたキーを、パソコンにだけ保存する

```bash
aws configure --profile taskboard
# AWS Access Key ID / AWS Secret Access Key：表示されたキー
# Default region name：ap-southeast-2
# Default output format：json
export AWS_PROFILE=taskboard   # このターミナルでは、このプロファイルを使う
```

**アクセスキーの決まり（必ず守る）**

- コード・`.env`・GitHub・チャット（AI を含む）に**貼らない**。キーは `~/.aws/credentials` にだけ置く
- 使わなくなったら、コンソールでキーを**無効化・削除**する
- 漏れたかもしれないときは、すぐにキーを削除する

### 5.4 確かめる

```bash
aws sts get-caller-identity   # だれとしてログインしているか
aws configure get region      # 使うリージョン
```

- `aws sts get-caller-identity` で、アカウント ID（12桁）が出れば成功です
- `"Arn"` が `:root` で終わっていたら、ルートユーザーで操作しています。ルートユーザーでは作業せず、方法 A か B に切り替えます

---

## 6. Terraform のコード（`infra/`）

### 6.1 ファイルの構成

| ファイル | 中身 | 段階 |
|---|---|---|
| `main.tf` | Terraform と AWS プロバイダーの設定、リージョン、作るものすべてに付けるタグ | 1 |
| `variables.tf` | 外から渡す値（リージョン、名前の先頭、通信を許可する自分の IP、EC2 の大きさ） | 1 |
| `network.tf` | VPC・パブリックサブネット・インターネットゲートウェイ・ルートテーブル | 1 |
| `ec2.tf` | セキュリティグループ・Session Manager 用の IAM ロール・EC2 | 1 |
| `outputs.tf` | 作ったあとに表示する値（EC2 の ID、公開 IP、中に入るコマンド） | 1 |

段階2以降で、データベースの接続先やアプリの設定を足していきます。

### 6.2 段階1で作るもの

| Terraform のリソース | 作るもの | 主な設定 |
|---|---|---|
| `aws_vpc` | VPC | `10.0.0.0/16` |
| `aws_internet_gateway` | インターネットゲートウェイ | — |
| `aws_subnet` | パブリックサブネット | `10.0.1.0/24`。起動した EC2 に公開 IP を付ける |
| `aws_route_table` ＋ `aws_route_table_association` | ルートテーブル | VPC の外あて（`0.0.0.0/0`）はインターネットゲートウェイへ |
| `aws_security_group` | セキュリティグループ | 外からは**自分の PC の IP（`allowed_cidr`）から 8080 番への通信だけ**受ける（6.3）。SSH の22番は開けない。外への通信はすべて許可 |
| `aws_iam_role` ＋ `aws_iam_role_policy_attachment` ＋ `aws_iam_instance_profile` | EC2 に渡す権限 | Session Manager に必要な `AmazonSSMManagedInstanceCore` だけ |
| `aws_instance` | EC2 | t4g.micro（ARM・メモリ 1GB）、Amazon Linux 2023、ディスク 8GB（暗号化）、IMDSv2 必須。起動時に Docker とスワップ 1GB を用意する |

### 6.3 セキュリティグループ：自分の PC からだけ受ける

セキュリティグループで「どこから（IP）」「どのポートへ」の通信を受けるかを決めます。`0.0.0.0/0`（どこからでも）にすると、世界中のだれでもアプリにアクセスできてしまうので、**自分の PC の IP からだけ**受けるようにします。

| ポート | 開けるか | 理由 |
|---|---|---|
| 8080 | 自分の IP からだけ開ける | 画面（React）とサーバー（Spring Boot の API）は、Dockerfile で**1つの jar にまとめて 8080 番で配信**する。画面用に別のポートはいらない |
| 5173 | 開けない | Vite の開発用サーバーのポート。本番では使わない（画面はビルドして jar に入っている） |
| 22（SSH） | 開けない | 中に入るのは Session Manager を使う（ポートを開けなくてよい） |

自分の PC の公開 IP を調べて、`infra/terraform.tfvars` に書きます（`*.tfvars` は Git に入れない設定にしてある。IP は人に見せるものではないため）。

```bash
curl -s https://checkip.amazonaws.com    # 自分の PC の公開 IP（AWS のサービス）
echo "allowed_cidr = \"$(curl -s https://checkip.amazonaws.com)/32\"" > infra/terraform.tfvars
```

- `/32` は「この IP 1つだけ」という意味
- 家のネットワークの IP は、ルーターの再起動などで**変わることがある**。カフェなど別の場所からも使えない。つながらなくなったら、IP を調べ直して `terraform.tfvars` を書き換え、`terraform apply` する（セキュリティグループのルールだけが変わり、EC2 は作り直されない）
- `0.0.0.0/0` は変数のチェック（validation）で受け付けないようにしてある

### 6.4 秘密の値（段階2から）

データベースのパスワードなどの秘密の値は、`.tf` ファイルに書かず、実行するときに環境変数で渡します（`TF_VAR_` で始めると Terraform の変数になる）。Terraform の変数には `sensitive = true` を付け、画面に表示されないようにします。

```bash
export TF_VAR_db_password='…'    # 値はコードやチャットに書かない
```

それでも、**state ファイルには秘密の値がそのまま入る**ので、state は Git に入れません。`.gitignore` に次を入れてあります。

```gitignore
.terraform/
*.tfstate
*.tfstate.*
*.tfvars
*.tfplan
crash.log
```

- `.terraform.lock.hcl`（プロバイダーの版を固定するファイル）は Git に入れる
- state はしばらく自分のパソコンにだけ置く。パソコンが壊れると state がなくなるので、慣れてきたら S3 に置く方法（リモートの state）を検討する

---

## 7. 段階1：EC2 まで作る

### 7.1 作る

```bash
cd infra
terraform init
# 先に 6.3 で infra/terraform.tfvars に allowed_cidr を書いておく
terraform plan    # 作られるものを読む（10個）
terraform apply   # 読んで問題なければ yes と入力する
```

- plan では、6.2 の表のものだけが作られることを確かめる。NAT Gateway やロードバランサーが入っていないかも見る
- セキュリティグループの `ingress` が 8080 番・自分の IP（`/32`）の1つだけになっているかも見る
- 終わると、EC2 の ID・公開 IP・中に入るコマンドが表示される（`terraform output` でも見られる）

### 7.2 確かめる

```bash
# EC2 が動いているか
aws ec2 describe-instances --instance-ids "$(terraform output -raw instance_id)" \
  --query 'Reservations[].Instances[].State.Name' --output text   # running と出れば OK

# Session Manager で中に入る（数分たってから。起動直後はまだつながらないことがある）
aws ssm start-session --target "$(terraform output -raw instance_id)"
```

中に入れたら、次を確かめて `exit` で出ます。

```bash
docker --version          # Docker が入っている
sudo systemctl is-active docker   # active と出れば Docker が動いている
free -h                   # Swap が 1.0Gi になっている
```

session-manager-plugin がなくても、**Run Command**（コマンドを送って結果だけ受け取る仕組み）で同じことを確かめられます。

```bash
ID="$(terraform output -raw instance_id)"
CMD=$(aws ssm send-command --instance-ids "$ID" --document-name AWS-RunShellScript \
  --parameters 'commands=["docker --version","systemctl is-active docker","free -h"]' \
  --query Command.CommandId --output text)
aws ssm wait command-executed --command-id "$CMD" --instance-id "$ID"
aws ssm get-command-invocation --command-id "$CMD" --instance-id "$ID" --query StandardOutputContent --output text
```

外からのポートの開き方は、自分の Mac から確かめます。

```bash
nc -vz -G 5 "$(terraform output -raw public_ip)" 8080   # Connection refused なら OK（EC2 まで届いている。アプリはまだ動いていない）
nc -vz -G 5 "$(terraform output -raw public_ip)" 22     # タイムアウトすれば OK（セキュリティグループで止まっている）
```

> **確かめた結果（2026-12-03）**：`terraform apply` で10個が作られ、EC2（t4g.micro・arm64）は running になりました。Run Command で、Docker 25.0.14 が active、Swap 1.0Gi、ec2-user が docker グループに入っていること、EC2 からインターネットに出られることを確かめました。Java と Node.js は EC2 に入っていません（アプリの Docker イメージの中に入っているので、いらない）。外からは 8080 番が Connection refused、22 番がタイムアウトで、セキュリティグループのとおりでした。

### 7.3 止める・起動する・消す

```bash
aws ec2 stop-instances  --instance-ids "$(terraform output -raw instance_id)"   # 止める（サーバーと公開 IP の料金が止まる）
aws ec2 start-instances --instance-ids "$(terraform output -raw instance_id)"   # 起動する（公開 IP は変わる）

terraform plan -destroy   # 消えるものを読む
terraform destroy         # 段階1で作ったものをすべて消す
```

---

## 8. 段階2〜4（これから書き足す）

| 段階 | 予定している内容 |
|---|---|
| 2 | EC2 から Neon につながるかを確かめる。Neon の接続先を Terraform の変数で渡せるようにする |
| 3 | アプリのイメージを EC2 に届ける方法を決める（例：ECR に置いて EC2 で取り込む）。Apple シリコンの Mac で作るイメージは ARM 用で、t4g（ARM）の EC2 でそのまま動く。8080 番で起動し（セキュリティグループは段階1で自分の IP にだけ開けてある）、環境変数（[公開手順書](deploy.md) の 3章と同じ）を渡して起動する |
| 4 | HTTPS をどうするか決める（例：CloudFront を前に置く）。ログインの Cookie を HTTPS で守るために必要。公開したあとの確認は [公開手順書](deploy.md) の 4章と同じ |

---

## 9. 片付けと料金

- EC2 は、**作ってから消すまで料金がかかる**（t4g.micro・公開 IP・ディスクで月約12〜13ドル。クレジットから引かれる）。使わないときは 7.3 の方法で止めるか、消す
- `terraform destroy` で消しても、Neon のデータは消えない
- 料金は、マネジメントコンソールの「請求を管理」で確かめる。アカウントには支出上限（月20ドル）を設定してある

---

## 10. AI（Claude Code）に任せるときの決まり

コマンドの実行を AI に任せると速く進められますが、AWS では間違った操作がそのまま料金やデータの削除につながります。次を守ります。

| 種類 | 例 | 決まり |
|---|---|---|
| 見るだけのコマンド | `aws sts get-caller-identity`、`terraform plan`、`aws ec2 describe-instances` | AI に任せてよい |
| 作る・変えるコマンド | `terraform apply`、`aws ec2 stop-instances` | AI が実行する前に、**plan の内容を人が読んで**から許可する |
| 消すコマンド | `terraform destroy`、`aws ec2 terminate-instances` | **人が意図して頼んだときだけ**。AI が自分の判断で実行しない |
| 秘密の値 | アクセスキー、`DB_PASSWORD`、`APP_PASSWORD` | **チャットに貼らない**。AI には「環境変数 `TF_VAR_…` に入れてある」とだけ伝える |

- **一気に作らない**。段階ごとに作って確かめる（3章）。AI が大きな構成を提案してきたら、学習用に必要なものだけに絞る
- Claude Code は、コマンドを実行する前に確認を求めてくる。内容が分からないときは許可せず、「このコマンドは何をするのか」を先に聞く
- Terraform のコードを AI に書かせたときも、`terraform plan` の結果を人が読み、意図したものだけが作られることを確かめてから `apply` する

---

## 11. まだ決めていないこと・確かめること

| 項目 | 内容 | いつ |
|---|---|---|
| `aws login` が使えるか | **確認済み（2026-12-03）**：使えた（5.2） | — |
| 使えるリージョン | **確認済み（2026-12-03）**：シドニーだけ。東京は使えない（2.3） | — |
| イメージの届け方 | ECR を使うか、ほかの方法にするか（8章） | 段階3 |
| HTTPS | CloudFront を使うか、ほかの方法にするか（8章） | 段階4 |
| Neon の場所 | シンガポールのままか、シドニーに作り直すか（2.3） | 公開して速さを見てから |
| state の置き場所 | パソコンのままか、S3 に置くか（6.4） | 慣れてから |
| 公開先をどうするか | Render と AWS の両方で動かすか、どちらかにするか | AWS で動いてから |

---

## 参考

- [Login for AWS local development using console credentials（aws login）](https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-sign-in.html)
- [AWS Systems Manager Session Manager](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager.html)
- [Session Manager プラグインのインストール](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html)
- [Amazon EC2 の料金](https://aws.amazon.com/ec2/pricing/on-demand/)
- [AWS App Runner availability change](https://docs.aws.amazon.com/ja_jp/apprunner/latest/dg/apprunner-availability-change.html)
- [Terraform AWS Provider](https://registry.terraform.io/providers/hashicorp/aws/latest/docs)
