# AWS 公開手順書：タスク管理アプリ（カンバンボード）

このアプリを **AWS** に公開するための手順と、その解説をまとめた資料です。AWS のマネジメントコンソール（ブラウザの管理画面）を手で操作するのではなく、**AWS CLI** と **Terraform** を使い、コマンドを AI（Claude Code）に実行させて公開します。

AWS・Terraform・IaC を初めて使う人が読むことを前提に、言葉の意味から説明しています。

> 状態：**計画**（2026-12-03 作成）。この資料は手順と考え方をまとめたもので、まだ AWS に公開はしていません。Terraform のコード（`infra/`）の追加と、実際の公開は、別の Issue で行います。今の公開先は Render と Neon です（[公開手順書](deploy.md)）。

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
| **コンテナ / Docker** | アプリを、動かすのに必要なもの（Java など）ごと1つの箱（イメージ）にまとめる仕組み。このリポジトリのルートの `Dockerfile` で、画面とサーバーを1つのイメージにしている |
| **Lightsail** | AWS の中の、簡単で料金が定額のサービス群。その中の「コンテナサービス」に Docker のイメージを渡すと、HTTPS の URL 付きで公開してくれる |
| **IAM** | AWS の「だれが何をできるか」（権限）を管理する仕組み。必要な権限だけを与える「**最小権限**」が基本 |

### Terraform の基本のコマンド

| コマンド | すること |
|---|---|
| `terraform init` | 準備。AWS とやりとりするための部品（プロバイダー）をダウンロードする。最初に1回 |
| `terraform plan` | **何が作られ・変わり・消えるかを表示するだけ**（まだ何もしない）。実行前に必ず読む |
| `terraform apply` | plan の内容を実際に行う。`yes` と入力するまで実行されない |
| `terraform destroy` | Terraform で作ったものをすべて消す。料金を止めたいときに使う |

---

## 2. 構成と、選んだ理由

### 2.1 構成

```mermaid
flowchart LR
  B[ブラウザ<br>PC・スマホ] -- "HTTPS<br>https://〜.amazonlightsail.com" --> L[AWS Lightsail<br>コンテナサービス<br>Spring Boot + 画面]
  L -- "DB_URL などの<br>環境変数で接続" --> N[(Neon<br>PostgreSQL<br>今のものをそのまま使う)]
  P[開発する人のパソコン<br>Claude Code] -- "AWS CLI・Terraform" --> L
```

- アプリは、今と同じ `Dockerfile` でイメージを作り、**Lightsail のコンテナサービス**で動かす
- データベースは、**今の Neon をそのまま使う**（AWS にデータベースは作らない）
- Lightsail が HTTPS を受けて、アプリには `X-Forwarded-Proto` で「HTTPS で来た」と伝える。サーバーはこれを信じる設定（`server.forward-headers-strategy=native`）になっているので、ログインの Cookie には自動で `Secure` が付く。Render のときと同じで、サーバーのコードは変えなくてよい

### 2.2 比べたもの

| 候補 | 月額の目安 | 良い点 | 採用しなかった理由 |
|---|---|---|---|
| **Lightsail コンテナサービス（Nano）** | 約7ドル | 料金が定額。HTTPS の URL が最初から付く。作るものが少なく、Terraform のコードも短い | （採用） |
| EC2（仮想サーバー）＋ Docker | 約10〜12ドル（サーバー・公開 IP・ディスク） | AWS の基本で、講義でもよく出てくる。自由に設定できる | HTTPS の設定（ドメインと証明書）を自分でする必要があり、ネットワークなど作るものも多い。初めての公開には手順が多すぎる |
| VPC ＋ ECS（Fargate）＋ ECR ＋ ALB ＋ RDS ＋ S3・CloudFront | 約70ドル〜 | 実際の会社のサービスに近い本格的な構成。講義の例でもよく使われる。画面（S3・CloudFront）とサーバーを分けて置ける | 支出上限（20ドル）を大きく超える。このアプリは画面をサーバーの jar に入れて一緒に配信する作りなので、S3・CloudFront を分ける必要もない |
| ECS（Fargate）＋ ロードバランサー | 約25ドル〜 | 本格的な構成で、大きなサービスで使われる | ロードバランサーだけで月16ドル前後かかり、支出上限（20ドル）を超えやすい |
| App Runner | — | コンテナを渡すだけで公開できる | 2026年4月30日から、新しい利用者は使えない |
| RDS（AWS の PostgreSQL） | 約15ドル〜 | すべて AWS にそろう | 料金がかかり、上限に近づく。Neon は無料で、今のデータもそのまま使える |

- 料金は 2026年12月時点で調べた目安です。使う前に [Lightsail の料金ページ](https://aws.amazon.com/lightsail/pricing/) で確かめてください
- メモリが足りずに起動しないときは、1つ上の **Micro（1GB、約10ドル）** に変える（Terraform の `power` を `micro` にするだけ）

### 2.3 リージョン

- 新しいしくみで作った AWS アカウント（Builder ID でログインするもの）は、**使えるリージョンが1つに決められている**ことがあります。このプロジェクトのアカウントはシドニー（`ap-southeast-2`）でした。5.4 の方法で確かめ、そのリージョンを使います
- Neon は今シンガポールにあります。シドニーとシンガポールの間は少し時間がかかるので、表示が遅いと感じたら、Neon の新しいプロジェクトをシドニーに作って引っ越すことを検討します（あとで決める）

---

## 3. 全体の流れ

```mermaid
flowchart TD
  A[4. ツールを入れる<br>AWS CLI・Terraform・lightsailctl] --> B[5. AWS アカウントとの認証設定]
  B --> C[6. Terraform のコードを書く<br>別の Issue]
  C --> D[7.1 コンテナサービスを作る<br>terraform apply]
  D --> E[7.2 イメージを作って送る<br>docker build・push-container-image]
  E --> F[7.3 イメージを起動する<br>terraform apply]
  F --> G[8. 公開したあとの確認]
```

- 最初の1回は、上の順にすべて行う
- 2回目からの公開し直しは、7.2 と 7.3 だけでよい

---

## 4. ツールを入れる（最初の1回だけ）

Mac で Homebrew を使う場合です。

```bash
brew install awscli                       # AWS CLI
brew tap hashicorp/tap
brew install hashicorp/tap/terraform      # Terraform
brew install aws/tap/lightsailctl         # Lightsail にイメージを送るための追加の道具
```

入ったかどうかを確かめます。

```bash
aws --version         # aws-cli/2.32.0 以上なら、5.2 の aws login が使える
terraform -version
lightsailctl --version
docker --version      # Docker Desktop を起動しておく
```

---

## 5. AWS アカウントとの認証設定

### 5.1 考え方

CLI や Terraform が AWS を操作するには、「だれが操作しているか」を証明する**認証情報**が必要です。方法は2つあります。

| 方法 | 仕組み | 安全さ |
|---|---|---|
| **A. `aws login`（おすすめ）** | ブラウザでいつもどおり AWS にログインすると、CLI に**短い時間だけ使える**認証情報が渡される。15分ごとに自動で更新され、パソコンに長く使えるキーは残らない | 高い。キーが漏れる心配がほとんどない |
| B. IAM ユーザーのアクセスキー | IAM ユーザーを作り、アクセスキー（ID とシークレット）を発行してパソコンに保存する | 低め。キーが漏れると、だれでもそのユーザーとして操作できてしまう（MFA でも防げない） |

まず A を試し、使えなかったときだけ B にします。

### 5.2 方法 A：`aws login`

```bash
aws login
```

1. ブラウザが開くので、いつものメールアドレスでログインする（MFA も求められる）
2. 「CLI へのアクセスを許可するか」と聞かれたら許可する
3. 使うリージョンを聞かれたら、2.3 で確かめたリージョン（例：`ap-southeast-2`）を入力する
4. 終わったら `aws logout` で認証情報を消せる

> **確かめた結果（2026-12-03）**：新しいしくみ（Builder ID）でログインするこのプロジェクトのアカウントでも、`aws login` は使えました。ブラウザでログインすると「どのアカウントで使うか」を選ぶ画面が出るので、プロジェクト（例：Golden Hour Code）を選びます。認証後の `aws sts get-caller-identity` の `"Arn"` は `assumed-role/AccountFullAccessRole/…` で、ルートユーザーではありません。ただし**アカウントのすべてを操作できる強い権限**なので、10章の決まりを守って使います。

使えなかったときは、5.3 の方法 B にします。

### 5.3 方法 B：IAM ユーザーのアクセスキー（A が使えないとき）

新しいしくみのアカウントでは、IAM ユーザーは「**プログラムからのアクセス専用**」とされています（コンソールにはログインできない）。CLI や Terraform から使うのは、まさにこの用途です。

1. マネジメントコンソールで IAM を開き、「ユーザーの作成」でユーザーを作る（例：`terraform-taskboard`）
2. 権限（ポリシー）は、必要なものだけを付ける（最小権限）。今回 Terraform で扱うのは Lightsail だけなので、Lightsail を操作できる権限に絞る
3. 作ったユーザーの「セキュリティ認証情報」で、アクセスキーを作る（用途は「コマンドラインインターフェイス (CLI)」）
4. 表示されたキーを、パソコンにだけ保存する

```bash
aws configure --profile taskboard
# AWS Access Key ID / AWS Secret Access Key：表示されたキー
# Default region name：2.3 で確かめたリージョン
# Default output format：json
export AWS_PROFILE=taskboard   # このターミナルでは、このプロファイルを使う
```

**アクセスキーの決まり（必ず守る）**

- コード・`.env`・GitHub・チャット（AI を含む）に**貼らない**。キーは `~/.aws/credentials` にだけ置く
- 使わなくなったら、コンソールでキーを**無効化・削除**する
- 漏れたかもしれないときは、すぐにキーを削除する

### 5.4 確かめる

```bash
aws sts get-caller-identity              # だれとしてログインしているか
aws configure get region                 # 使うリージョン
aws lightsail get-regions --query "regions[].name"   # Lightsail が使えるか
```

- `aws sts get-caller-identity` で、アカウント ID（12桁）が出れば成功です
- `"Arn"` が `:root` で終わっていたら、ルートユーザーで操作しています。ルートユーザーでは作業せず、方法 A か B に切り替えます

---

## 6. Terraform で作るもの

コードは、別の Issue でリポジトリの `infra/` に置く予定です。

### 6.1 フォルダの構成（予定）

```text
infra/
├── main.tf          # Terraform と AWS プロバイダーの設定、リージョン
├── lightsail.tf     # コンテナサービスと、その上で動かすイメージ
├── variables.tf     # 外から渡す値（リージョン、イメージ、秘密の値など）
└── outputs.tf       # 作ったあとに表示する値（公開 URL など）
```

### 6.2 作るもの

| Terraform のリソース | 作るもの | 主な設定 |
|---|---|---|
| `aws_lightsail_container_service` | コンテナサービス（アプリを動かす場所） | 大きさ `power = "nano"`、台数 `scale = 1` |
| `aws_lightsail_container_service_deployment_version` | その上で動かすイメージと設定 | イメージ、環境変数、待ち受けるポート `8080`、ヘルスチェックのパス `/` |

### 6.3 環境変数と秘密の値

アプリに渡す環境変数は、Render のときと同じです（[公開手順書](deploy.md) の 3章）。

| 名前 | 値 | 秘密か |
|---|---|---|
| `DB_URL` | Neon の `jdbc:postgresql://…?sslmode=require` | — |
| `DB_USERNAME` | Neon のユーザー名 | — |
| `DB_PASSWORD` | Neon のパスワード | **秘密** |
| `APP_PASSWORD` | ログインのパスワード | **秘密** |
| `PORT` | `8080` | — |
| `JAVA_TOOL_OPTIONS` | `-XX:MaxRAMPercentage=75` | — |

- 秘密の値は `.tf` ファイルに書かず、実行するときに環境変数で渡す（`TF_VAR_` で始めると Terraform の変数になる）。Terraform の変数には `sensitive = true` を付け、画面に表示されないようにする

```bash
export TF_VAR_db_password='…'    # 値はコードやチャットに書かない
export TF_VAR_app_password='…'
```

- それでも、**state ファイルには秘密の値がそのまま入る**ので、state は Git に入れない。`.gitignore` に次を足す

```gitignore
# Terraform（state には秘密の値が入るので Git に入れない）
.terraform/
*.tfstate
*.tfstate.*
*.tfvars
```

- state はしばらく自分のパソコンにだけ置く。パソコンが壊れると state がなくなるので、慣れてきたら S3 に置く方法（リモートの state）を検討する

---

## 7. 公開する

コンテナサービスがないとイメージを送れないので、Terraform を2回に分けて実行します。

### 7.1 コンテナサービスを作る

```bash
cd infra
terraform init
terraform plan   -target=aws_lightsail_container_service.app   # 作られるものを読む
terraform apply  -target=aws_lightsail_container_service.app
```

### 7.2 イメージを作って送る

```bash
# リポジトリのルートで実行する
docker build --platform linux/amd64 -t taskboard:latest .
aws lightsail push-container-image \
  --service-name taskboard --label app --image taskboard:latest
```

- **`--platform linux/amd64` を忘れない**。Apple シリコン（M1 など）の Mac は、何も指定しないと ARM 用のイメージを作るが、Lightsail のコンテナは x86（amd64）で動くため、そのままでは起動しない
- 送り終わると、`:taskboard.app.1` のような名前が表示される。これが Lightsail の中でのイメージの名前で、送るたびに最後の数字が増える

### 7.3 イメージを起動する

```bash
cd infra
terraform plan  -var='image=:taskboard.app.1'
terraform apply -var='image=:taskboard.app.1'
```

- 起動には数分かかる。`terraform output` で公開 URL（`https://taskboard.….amazonlightsail.com`）を確かめる
- 2回目からは、7.2 でイメージを送り、表示された新しい名前で 7.3 を実行すれば公開し直せる

---

## 8. 公開したあとの確認

[公開手順書](deploy.md) の 4章と同じ内容を確かめます。

- 公開 URL を開き、`APP_PASSWORD` でログインできる。間違ったパスワードでは「パスワードが違います」と出る
- タスクの登録・編集・移動・並べ替え・削除ができ、開き直しても残っている
- うまく動かないときは、ログを見る

```bash
aws lightsail get-container-log --service-name taskboard --container-name app
```

- ログの読み方（`APP_PASSWORD にログインのパスワードを設定してください` など）は、[公開手順書](deploy.md) の 5章と同じ

---

## 9. 片付けと料金

- Lightsail のコンテナサービスは、**作ってから消すまで、使っていなくても料金がかかる**（Nano で月約7ドル、時間単位で計算）
- 試し終わって止めたいときは、次で消す。Neon のデータは消えない

```bash
cd infra
terraform plan -destroy   # 消えるものを読む
terraform destroy
```

- 料金は、マネジメントコンソールの「請求を管理」で確かめる。アカウントには支出上限（月20ドル）を設定してある

---

## 10. AI（Claude Code）に任せるときの決まり

コマンドの実行を AI に任せると速く進められますが、AWS では間違った操作がそのまま料金やデータの削除につながります。次を守ります。

| 種類 | 例 | 決まり |
|---|---|---|
| 見るだけのコマンド | `aws sts get-caller-identity`、`terraform plan`、ログを見る | AI に任せてよい |
| 作る・変えるコマンド | `terraform apply`、`aws lightsail push-container-image` | AI が実行する前に、**plan の内容を人が読んで**から許可する |
| 消すコマンド | `terraform destroy`、`aws lightsail delete-…` | **人が意図して頼んだときだけ**。AI が自分の判断で実行しない |
| 秘密の値 | アクセスキー、`DB_PASSWORD`、`APP_PASSWORD` | **チャットに貼らない**。AI には「環境変数 `TF_VAR_…` に入れてある」とだけ伝える |

- Claude Code は、コマンドを実行する前に確認を求めてくる。内容が分からないときは許可せず、「このコマンドは何をするのか」を先に聞く
- Terraform のコードを AI に書かせたときも、`terraform plan` の結果を人が読み、意図したものだけが作られることを確かめてから `apply` する

---

## 11. まだ決めていないこと・確かめること

| 項目 | 内容 | いつ |
|---|---|---|
| `aws login` が使えるか | **確認済み（2026-12-03）**：使えた（5.2） | — |
| 使えるリージョン | **確認済み（2026-12-03）**：シドニー（`ap-southeast-2`）で Lightsail が使えた（5.4） | — |
| Neon の場所 | シンガポールのままか、シドニーに作り直すか（2.3） | 公開して速さを見てから |
| state の置き場所 | パソコンのままか、S3 に置くか（6.3） | 慣れてから |
| 公開先をどうするか | Render と AWS の両方で動かすか、どちらかにするか | AWS で動いてから |

---

## 参考

- [Amazon Lightsail の料金](https://aws.amazon.com/lightsail/pricing/)
- [Lightsail のコンテナサービス（よくある質問）](https://docs.aws.amazon.com/lightsail/latest/userguide/amazon-lightsail-faq-containers.html)
- [Login for AWS local development using console credentials（aws login）](https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-sign-in.html)
- [AWS App Runner availability change](https://docs.aws.amazon.com/ja_jp/apprunner/latest/dg/apprunner-availability-change.html)
- [Terraform AWS Provider：aws_lightsail_container_service](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lightsail_container_service)
- [Terraform AWS Provider：aws_lightsail_container_service_deployment_version](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lightsail_container_service_deployment_version)
