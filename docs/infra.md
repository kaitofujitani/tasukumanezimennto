# インフラ構成書：タスク管理アプリ（カンバンボード）

サーバー版を AWS で動かしている環境の構成と、主な設定、運用のしかたをまとめた資料です。
Terraform のコードは書き写していません。正確な値は [`infra/`](../infra/) の `.tf` ファイルを見てください（値は変わることがあるため、この資料には設計の要点だけを書きます）。

> 状態：2026-12-05 時点。段階4（CloudFront で HTTPS にする）まで完了。

---

## 1. 環境の一覧

| 環境 | 画面・サーバー | データベース | 作り方 | 資料 |
|---|---|---|---|---|
| 開発 | 手元の Mac（Vite 5173・Spring Boot 8080） | Docker の PostgreSQL 18（5432） | `backend/compose.yaml` | [README](../README.md#サーバー版) |
| 公開（Render） | Render（無料・Docker） | Neon（無料） | Render の管理画面 | [公開手順書](deploy.md) |
| 公開（AWS） | EC2（Docker） | Neon（シドニー） | **Terraform（`infra/`）** ＋ スクリプト | この資料 |
| 試作版 | GitHub Pages（`index.html`） | ブラウザの localStorage | `main` にマージ | [README](../README.md#試作版) |

- どの環境でも、ルートの `Dockerfile` で画面とサーバーを1つの jar にまとめ、8080 番で両方を配信する（AWS と Render は同じイメージの作り方）
- 接続先とパスワードは環境変数（`DB_URL`・`DB_USERNAME`・`DB_PASSWORD`・`APP_PASSWORD`）で切り替える（[API設計書 1.5](api.md#15-環境変数)）

---

## 2. AWS の構成図

```mermaid
flowchart LR
  B[自分の PC のブラウザ] -- "HTTPS" --> CF["CloudFront<br>＋ Function（家の IP 以外は断る）"]
  CF -- "HTTP 8080<br>（CloudFront からだけ許可）" --> IGW[インターネット<br>ゲートウェイ]
  subgraph AWS["AWS（シドニー ap-southeast-2）"]
    subgraph VPC["VPC"]
      subgraph PUB["パブリックサブネット（1つ）"]
        EC2["EC2 t4g.micro<br>Amazon Linux 2023（ARM）<br>Docker でアプリを動かす"]
      end
    end
    IGW --> EC2
    ECR[(ECR<br>イメージの置き場所)]
    PS[(Parameter Store<br>接続情報・暗号化)]
    SSM[Systems Manager<br>Session Manager・Run Command]
    ECR -- pull --> EC2
    PS -- 起動のときに読む --> EC2
    SSM -. 中に入る・コマンドを送る .-> EC2
  end
  EC2 -- "PostgreSQL（TLS）" --> N[(Neon<br>シドニー)]
  M["開発する人の Mac<br>AWS CLI・Terraform・Docker"] -- "docker push" --> ECR
  M -- "terraform apply" --> AWS
  M -- "deploy.sh" --> SSM
```

- ブラウザは CloudFront に HTTPS でつなぐ（`https://〈ランダムな名前〉.cloudfront.net`。証明書は CloudFront のもの）。CloudFront から EC2 までは AWS の中の通信で、HTTP で送る
- 画面とサーバーは同じ EC2 で、1つのコンテナとして動かす
- データベースは AWS に作らず（RDS は使わない）、Neon を使う。EC2 と同じシドニーに置いて、待ち時間を減らしている
- プライベートサブネット・NAT Gateway・ロードバランサーは作らない（料金を抑えるため。[4章](#4-この構成にした理由)）
- 22 番（SSH）は開けない。中に入るときやコマンドを送るときは Systems Manager を使う

---

## 3. 使っているものと主な設定

| 区分 | もの | 主な設定 | 作り方 |
|---|---|---|---|
| 場所 | リージョン | シドニー（`ap-southeast-2`）。このアカウントは東京を使えない | Terraform（変数） |
| ネットワーク | VPC・パブリックサブネット1つ・インターネットゲートウェイ・ルートテーブル | VPC の外あての通信はインターネットゲートウェイへ。サブネットで起動した EC2 に公開 IP を付ける | Terraform（`network.tf`） |
| HTTPS の入口 | CloudFront | `http://` で来たら `https://` に移す。キャッシュはしない（`Managed-CachingDisabled`）。ヘッダー・Cookie は Host 以外すべて EC2 に送る（`Managed-AllViewerExceptHostHeader`）。IPv6 は受けない。日本を含む地域の拠点だけ使う（`PriceClass_200`） | Terraform（`cloudfront.tf`） |
| 開ける人の制限 | CloudFront Function | リクエストのたびに、見ている人の IP が `allowed_cidr` か確かめ、違えば 403 で断る | Terraform（`cloudfront.tf`） |
| ファイアウォール | セキュリティグループ | 受けるのは **CloudFront からの 8080 番だけ**（AWS が管理する CloudFront の IP の一覧 `com.amazonaws.global.cloudfront.origin-facing` を使う）。外への通信はすべて許可 | Terraform（`ec2.tf`） |
| サーバー | EC2 | t4g.micro（ARM・メモリ 1GB）、Amazon Linux 2023。起動時に Docker とスワップを用意する。ディスクは暗号化。メタデータは IMDSv2 だけ | Terraform（`ec2.tf`） |
| 権限 | EC2 の IAM ロール | Session Manager・Parameter Store の読み取り（`AmazonSSMManagedInstanceCore`）と、ECR の読み取りだけ（`AmazonEC2ContainerRegistryReadOnly`） | Terraform（`ec2.tf`） |
| イメージ | ECR | push したときに脆弱性を調べる。古いイメージは自動で消し、新しいものを数個だけ残す | Terraform（`ecr.tf`） |
| 接続情報 | Parameter Store | `/taskboard/` の下に、DB の接続先・ユーザー名・パスワードと、ログインのパスワードを SecureString（暗号化）で置く | **手で登録**（state にパスワードが残らないよう、Terraform では作らない） |
| データベース | Neon | シドニー、PostgreSQL 18（開発用の `compose.yaml` とそろえている） | Neon の CLI（`neonctl`） |
| 共通 | タグ | Terraform で作るものすべてに `Project=taskboard`・`ManagedBy=terraform` を付ける | Terraform（`main.tf`） |

- 料金の目安は月12〜13ドル（EC2・公開 IP・ディスク）。CloudFront は毎月の無料枠（転送 1TB・リクエスト1,000万回・Function 200万回）に収まる。AWS のクレジットから引かれる。アカウントには支出上限（月20ドル）を設定してある
- EC2 を止めると、サーバーと公開 IP の料金はかからない（ディスクの料金だけ残る）。起動し直すと公開 IP が変わる

### 3.1 通信の決まり（ポート）

| ポート | 開けるか | 理由 |
|---|---|---|
| 443（HTTPS） | CloudFront が受ける | ブラウザが開く入口。家の IP 以外は CloudFront Function が断る |
| 8080 | CloudFront からだけ | 画面と API を1つの jar で配信している。HTTP で EC2 に直接つなぐことはできない |
| 5173 | 開けない | Vite の開発用。本番では画面はビルドして jar に入っている |
| 22（SSH） | 開けない | 中に入るのは Session Manager |

- 開いてよい IP は Terraform の変数 `allowed_cidr` で渡し、CloudFront Function の中に埋め込む。値は `infra/terraform.tfvars` に書き、Git には入れない。`0.0.0.0/0`（だれからでも）は変数のチェックで受け付けない
- 家の IP が変わったら、`terraform.tfvars` を書き換えて `terraform apply` する（CloudFront Function だけが変わる）
- セキュリティグループでは家の IP を見分けられない（CloudFront から EC2 への通信は CloudFront の IP から届くため）。そのため、断るのは CloudFront Function で行う
- アプリには、CloudFront が付けるヘッダー `CloudFront-Forwarded-Proto` を見て HTTPS で来たと判断させている（`start-app.sh` で Tomcat の設定を環境変数で渡す）。これでログインの Cookie に Secure（HTTPS のときだけ送る印）が付く。CloudFront は `X-Forwarded-Proto` を送らない

---

## 4. この構成にした理由

| 候補 | 月額の目安 | 結論 |
|---|---|---|
| **VPC ＋ EC2（パブリックサブネット1つ）＋ Neon** | 約12〜13ドル | **採用**。VPC・サブネット・EC2・セキュリティグループ・IAM という AWS の基本を学べ、料金のかかる部品を入れていない |
| Lightsail コンテナサービス | 約7ドル | 最初はこれを選んだが、VPC と EC2 を学ぶために変えた |
| ECS（Fargate）＋ ALB ＋ RDS ＋ NAT Gateway など | 約70ドル〜 | 支出上限（20ドル）を大きく超える。1人で使う学習用には重すぎる |
| App Runner | — | 2026年4月30日から新しい利用者は使えない |
| RDS（AWS の PostgreSQL） | 約15ドル〜 | 料金がかかる。Neon は無料で使える |

---

## 5. ディレクトリ構成（`infra/`）

```
infra/
├── main.tf               Terraform と AWS プロバイダーの設定、リージョン、共通のタグ
├── variables.tf          外から渡す値（リージョン、名前の先頭、許可する IP、EC2 の大きさ）とそのチェック
├── network.tf            VPC・パブリックサブネット・インターネットゲートウェイ・ルートテーブル
├── ec2.tf                セキュリティグループ・IAM ロール・EC2
├── ecr.tf                ECR とイメージの自動削除のルール
├── cloudfront.tf         CloudFront（HTTPS の入口）と、家の IP 以外を断る CloudFront Function
├── outputs.tf            apply のあとに表示する値（アプリの URL、EC2 の ID、公開 IP、中に入るコマンド、ECR の URL）
├── .terraform.lock.hcl   プロバイダーの版の固定（Git に入れる）
└── scripts/
    ├── deploy.sh         Mac で動かす：イメージを作って ECR に送り、EC2 にアプリを起動し直させる
    └── start-app.sh      EC2 で動かす：接続情報を読み、イメージを取ってきてコンテナを起動し直す
```

Git に入れないもの（`.gitignore` で除外）：

| ファイル | 理由 |
|---|---|
| `terraform.tfstate`・`*.tfstate.*` | Terraform が作ったものの記録。秘密の値もそのまま入る。今は自分の Mac にだけ置いている |
| `terraform.tfvars` | アプリを開いてよい自分の IP |
| `*.tfplan`・`.terraform/` | plan の結果と、ダウンロードしたプロバイダー |

---

## 6. 秘密の値の扱い

| 値 | 置き場所 | 決まり |
|---|---|---|
| AWS の認証情報 | `aws login` の一時的な認証情報（長く使えるアクセスキーは作らない） | コード・チャットに貼らない。ルートユーザーでは作業しない |
| DB の接続情報・ログインのパスワード | Parameter Store（SecureString） | `.tf` に書かない。登録は `read -s` で入力し、画面と履歴に残さない |
| EC2 の中の接続情報 | `/etc/taskboard.env`（root だけが読める） | `start-app.sh` が起動のたびに Parameter Store から書き直す。ログに出さない（`set -x` を使わない） |

---

## 7. 公開の流れと運用

### 7.1 公開する（公開し直すときも同じ）

```mermaid
flowchart LR
  M[Mac<br>docker build（ARM 用）] -- push --> E[ECR]
  M -- "Run Command で<br>start-app.sh を送る" --> C
  E -- pull --> C[EC2<br>docker run（8080 番）]
  P[Parameter Store] -- 接続情報 --> C
  C --> N[(Neon)]
```

```bash
aws login                    # AWS にログインする（時間がたって切れたら、もう一度）
bash infra/scripts/deploy.sh # Docker Desktop と EC2 を起動してから、リポジトリのルートで
```

- イメージのタグは `latest` とコミットの ID の2つを付ける
- コンテナは `--restart unless-stopped` で動かすので、EC2 を起動し直すとアプリも自動で起動する
- メモリが 1GB なので、`JAVA_TOOL_OPTIONS` で Java のメモリに上限を付けている
- 起動したかは EC2 の中で `docker logs taskboard` を見る。ブラウザでは `terraform -chdir=infra output app_url` の URL（`https://〜.cloudfront.net`）を開く

### 7.2 よく使うコマンド

| すること | コマンド |
|---|---|
| 構成を変える | `terraform -chdir=infra plan` で読んでから `terraform -chdir=infra apply` |
| EC2 を止める | `aws ec2 stop-instances --instance-ids "$(terraform -chdir=infra output -raw instance_id)"` |
| EC2 を起動する | `aws ec2 start-instances …` のあと、**`terraform -chdir=infra apply`** をする。起動し直すと EC2 の公開 DNS 名が変わるので、CloudFront の送り先を直す必要がある（数分かかる）。アプリは自動で起動する |
| EC2 の中に入る | `terraform -chdir=infra output ssm_command` で出るコマンド（session-manager-plugin が必要） |
| 接続情報の名前を確かめる | `aws ssm describe-parameters`（値は出さない） |
| すべて消す | `terraform -chdir=infra plan -destroy` で読んでから `destroy`。Parameter Store と Neon は残るので、要らなければ別に消す |

---

## 8. AI（Claude Code）に任せるときの決まり

| 種類 | 例 | 決まり |
|---|---|---|
| 見るだけ | `terraform plan`、`aws ec2 describe-instances` | 任せてよい |
| 作る・変える | `terraform apply`、`deploy.sh`、EC2 を止める | plan や内容を人が読んでから許可する |
| 消す | `terraform destroy`、`terminate-instances` | 人が意図して頼んだときだけ |
| 秘密の値 | パスワード、アクセスキー | チャットに貼らない。画面に出さずに Parameter Store に直接渡させる |

---

## 9. 残っている課題

| 項目 | 内容 |
|---|---|
| 開ける範囲 | 家の IP からだけなので、外出先やモバイル回線のスマホからは開けない |
| EC2 を起動し直したとき | CloudFront の送り先（EC2 の公開 DNS 名）が変わるので、`terraform apply` が要る。手間を減らすなら Elastic IP（固定の IP。止めているあいだも月3.6ドルほどかかる）を検討する |
| CloudFront の前で守る | 別の人が自分の CloudFront から、この EC2 につなぐことはできてしまう（セキュリティグループは CloudFront 全体を許可しているため）。ログインのパスワードで守っている。気になるなら、CloudFront が付ける秘密のヘッダーをアプリで確かめる |
| state の置き場所 | Mac にだけある。なくすと Terraform で管理できなくなるので、S3 に置くことを検討する |
| 公開先 | Render と AWS の両方を続けるか、どちらかにするか |

### 9.1 これまでの経緯

- 2026-12-03：Lightsail を使う計画から、VPC と EC2 を段階的に作る計画に変更。東京リージョンが使えないことが分かり、シドニーにした。段階1（EC2 まで）を作成
- 2026-12-05：段階3（ECR・Parameter Store・EC2 でアプリを動かす）を完了。Neon をオハイオからシドニーに作り直した（1つの操作に1秒前後かかっていたため）
- HTTP で開くと `crypto.randomUUID()` が使えずタスクを追加できない不具合が見つかり、#95 で直した
- 2026-12-05：段階4（CloudFront で HTTPS にする）を完了。家の IP 以外は CloudFront Function で断り、セキュリティグループは CloudFront からだけ受けるようにした。最初は CloudFront から `X-Forwarded-Proto` を送る設定にしたが届かず、CloudFront が付ける `CloudFront-Forwarded-Proto` をアプリに見させるようにした

---

## 参考

- [AWS CLI：aws login](https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-sign-in.html)
- [AWS Systems Manager Session Manager](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager.html)
- [Terraform AWS Provider](https://registry.terraform.io/providers/hashicorp/aws/latest/docs)
