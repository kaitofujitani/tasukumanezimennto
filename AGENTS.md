# AGENTS.md

This file provides guidance to Codex when working with code in this repository.

内容は [CLAUDE.md](CLAUDE.md)（Claude Code 向け）と揃えてある。どちらかを変えたら、もう一方も同じように更新する。

## 概要

ブラウザだけで動く、Trello 風のカンバン式タスク管理アプリ（固定3列・ドラッグ＆ドロップで移動）。HTML・CSS・JavaScript はすべて [index.html](index.html) にインラインで書かれている。この版にはビルド・パッケージマネージャ・依存ライブラリ・テスト・リンターは存在しない（移行中の `backend/`（Gradle）と `frontend/`（npm）は別）。

要件は [docs/requirements.md](docs/requirements.md) に概要をまとめ、機能・画面・データベース・API・技術の詳細は docs/ 内の別の資料に分けてある（一覧は [docs/README.md](docs/README.md)）。機能を足すときは、まず要件定義書と関係する資料に食い違わないかを確認し、変更したら該当する資料も更新する。

なお、資料はサーバーと PostgreSQL を使う版を前提に書いている。下の「アーキテクチャ」は、まだ移行前の今の実装（localStorage に保存する版）の説明。

## 実行・公開

- `open index.html` でブラウザで直接開く（サーバー不要）
- ローカルサーバーが必要な場合: `python3 -m http.server` → http://localhost:8000
- 動作確認は手動でブラウザ上で行う（自動テストなし）
- バックエンド（移行中・`backend/`）: `cd backend && docker compose up -d` で開発用 PostgreSQL を起動し、`APP_PASSWORD=<ログインのパスワード> ./gradlew bootRun` → http://localhost:8080 （`APP_PASSWORD` が未設定・空だと起動しない）。起動時に Flyway が `src/main/resources/db/migration/` の SQL を適用する。接続先は環境変数 `DB_URL` / `DB_USERNAME` / `DB_PASSWORD` で上書きでき、未設定なら `compose.yaml` の開発用 DB につなぐ。静的チェックは `./gradlew checkstyleMain checkstyleTest compileJava compileTestJava`（DB なしで動く。Checkstyle の設定は `config/checkstyle/checkstyle.xml`、Error Prone はコンパイルのたびに動く。どちらも指摘が1つでもあれば失敗する）。テストは `./gradlew test`（`./gradlew check` は静的チェックとテストの両方）。Testcontainers がテストのたびに使い捨ての PostgreSQL（`postgres:18`）を Docker で起動するので、Docker Desktop さえ動いていればよく、開発用 DB の起動はいらない（設定は `src/test/java/.../TestcontainersConfiguration.java`）
- テストデータ: テーブルができたあと（一度 `bootRun` したあと）に `cd backend && docker compose exec -T db psql -U taskboard -d taskboard < dev/seed.sql` で入れる。本番に入らないよう Flyway のマイグレーションには入れていない。実行するたびに tasks の行をすべて消して入れ直す。API はログインが必要。curl では `curl -c cookies.txt -X POST localhost:8080/api/login -H 'Content-Type: application/json' -d '{"password":"…"}'` でログインし、以後 `-b cookies.txt` を付けて呼ぶ（例: `curl -b cookies.txt localhost:8080/api/board`）。`POST`・`PATCH`・`DELETE` は Cookie `XSRF-TOKEN` の値をヘッダー `X-XSRF-TOKEN` にも付ける
- フロントエンド（移行中・`frontend/`、React + TypeScript + Vite）: `cd frontend && npm install` のあと、バックエンドを起動した状態で `npm run dev` → http://localhost:5173 。`/api` は Vite が 8080 に転送する。テストは `npm test`（Vitest + React Testing Library。fetch を偽のサーバーに差し替えて画面の動きを確かめる）、型チェックとビルドは `npm run build`（`dist/` に出力）、lint は `npm run lint`（oxlint。設定は `.oxlintrc.json`。警告も失敗にする。typescript-eslint がまだ TypeScript 7 に対応していないため ESLint ではなく oxlint を使う）
- 公開用のイメージ: リポジトリのルートの `Dockerfile` が画面とサーバーをビルドして 1 つの jar にまとめる（`docker build -t taskboard:local .`）。Render（無料・Docker）と Neon（PostgreSQL）での公開手順は [docs/deploy.md](docs/deploy.md)。待ち受けるポートは環境変数 `PORT`（未設定なら 8080）
- AWS（EC2・Docker）でも動かしている: 環境は `infra/` の Terraform で作り（`terraform -chdir=infra plan` で読んでから `apply`）、公開は `bash infra/scripts/deploy.sh`（事前に `aws login`）。構成図・主な設定・運用のコマンド・AI に任せるときの決まりは [docs/infra.md](docs/infra.md)。`terraform apply`・`destroy` など AWS のものを作る・変える・消す操作は、ユーザーの確認を得てから行う
- GitHub Pages で `main` ブランチのルートを公開している: https://kaitofujitani.github.io/tasukumanezimennto/ 。PR が `main` にマージされると数分で反映される。

## 開発用サーバーのポート（厳守）

- ポートは画面（Vite）5173・バックエンド（Spring Boot）8080・DB（PostgreSQL）5432 に固定する。ポートが使われていても、`--port 5174`・`PORT=8081`・`server.port=8081`・`-p 5433:5432` のように別のポートで起動してはいけない（`/api` の転送や URL がずれて、動作確認がうまくいかないため）。
- ポートが使われていたら、`bash .claude/skills/dev-up/free-ports.sh` で使っているプロセス・コンテナを表示してから止め、決まったポートで起動する。止めたものはユーザーに伝える。このプロジェクトの DB（`backend-db-1`）が 5432 を使っているときは、止めずにそのまま使う。
- 起動・停止の手順は、Claude Code のスキル `/dev-up`（[.claude/skills/dev-up/SKILL.md](.claude/skills/dev-up/SKILL.md)）にまとめてある。止めるときは `bash .claude/skills/dev-up/free-ports.sh --stop` を実行する。
- 画面は `vite.config.ts` の `strictPort: true` で、5173 が使われていると別のポートに逃げずにエラーで止まる。Claude Code では `.claude/hooks/guard-ports.sh` が、別のポートを指定した起動コマンドを止める。

## アーキテクチャ

React 版（`frontend/`）は mock/index.html の見た目と動きを移したもの。`App.tsx` がログイン画面とボード画面を切り替え、`components/Board.tsx` がボードのデータを持つ。操作したら先に画面を書き換え（並びの計算は `board.ts`）、そのあと `api.ts` で保存し、失敗したらエラーの帯を出して読み込み直す。見た目は Tailwind CSS（v4）のクラスを各部品の `className` に書く。色は `styles.css` の `@theme` に登録し（`bg-column`・`text-muted`・`border-line` など）、ダークモードは同じファイルの `prefers-color-scheme: dark` で上書きする。背景写真があるときだけ効かせる見た目は、`photo:` を付けたクラスで書く（例: `photo:bg-glass`）。以下は今の localStorage 版（ルートの index.html）の説明。

- **状態**: モジュールスコープの `cards` 配列（全カード）と、ドラッグ中のカード ID を持つ `draggingId`、詳細画面で開いているカードを持つ `editing`。
- **永続化**: `localStorage` のキー `board.v1` に JSON で保存。データ構造を変える場合は互換性のためキーのバージョンを上げるか、`load()` で移行処理を入れること。
- **カードの形**: `{ id, title, description, priority: "high" | "mid" | "low", due: "YYYY-MM-DD" | "", status: "todo" | "doing" | "done", created: number(ms) }`。`description` / `priority` / `due` は後から追加した項目なので、`load()` で欠けていれば既定値（`""` / `"mid"` / `""`）を補っている。
- **更新の流れ**: すべての操作は「`cards` を直接変更 → `save()` → `render()`」の順。`render()` はボードの DOM を毎回作り直す（差分更新はしない）。イベントハンドラは `onclick` などのプロパティ代入で設定している。
- **列**: `COLUMNS` 配列（`id` と表示名 `label`）で固定定義し、この順に表示する。詳細画面の「列」の選択肢もここから作る。
- **並び順**: 列内の順番は `cards` 配列内の順序そのもの（`order` のようなフィールドはない）。`render()` は `status` で絞り込むだけで並べ替えない。
- **自動の並べ替え**: 「並べ替え」ボタンを押したときだけ、`#sort` の値に対応する `COMPARE` の比較関数で `cards` 配列全体を `sort()` して保存する（表示のたびに並べ替えるのではない）。そのため、並べ替えたあとも手動で順番を調整できる。
- **優先度**: `PRIO`（並べ替え用の数値）と `PRIO_LABEL`（表示用）の2つの対応表がある。優先度を追加する場合は両方の対応表と、詳細画面の `<select>` の選択肢を揃えて更新する。
- **ドラッグ＆ドロップ**: HTML5 Drag and Drop API を使用。`dragover` で `cardAfter()` がマウスの Y 座標から挿入位置を求め、`.placeholder` の線を表示する。`drop` でカードを配列から抜き、`status` を書き換えて挿入先カードの直前（なければ末尾）に入れ直す。タッチ操作では動かない。
- **詳細画面**: `<dialog id="detail">` を `showModal()` で開く。入力は `oninput` / `onchange` でその場で `editing` に反映して `save()` → `render()` する（保存ボタンはない）。列の変更は移動先の列の末尾に入れ、「上へ」「下へ」は同じ列の隣のカードと配列内の位置を入れ替える。スマホではこの画面が列の移動・並べ替えの手段になる。
- **テーマ**: 色は `:root` の CSS 変数で定義し、`prefers-color-scheme: dark` で上書きしている。新しい色はこの変数に追加する。
- **背景写真**: 写真は `images/` に置き、`BACKGROUNDS` 配列（`{ src, credit, url }`）に登録する。`credit` は右下の `#credit` リンクの文言、`url` はそのリンク先（出典ページ）。現在の写真はすべて Wikimedia Commons のもので、ライセンスの詳細は [images/CREDITS.md](images/CREDITS.md) にある。写真を追加・削除したら `BACKGROUNDS` と CREDITS.md の両方を更新する。1枚 500KB 以下を目安に縮小・圧縮して置く。`setBackground()` が開くたびにランダムで1枚選び、読み込めたときだけ `body` に `has-bg` を付ける。`has-bg` のときは列とヘッダーを `--glass`（半透明）にする。写真は iPhone の Safari でも固定表示されるよう、`background-attachment: fixed` ではなく固定配置の `.bg` 要素に敷いている。写真は利用が許可されたものだけを使い、必要なら `credit` を表記する。React 版（`frontend/`）では、写真を `frontend/public/images/` に、一覧を `frontend/src/backgrounds.ts` の `BACKGROUNDS` に置いている。写真を足す・消すときは、両方の版と CREDITS.md をそろえる。

## Git 運用ルール（厳守）

作業は必ず「Issue → ブランチ → PR → マージ」の順で進める。例外は作らない。

1. **Issue を先に作る**: コードや資料を変える前に `gh issue create` で Issue を登録する（テンプレートは `.github/ISSUE_TEMPLATE/task.md`：背景・やること・完了条件）。既存の Issue があればそれを使う。ラベルは `enhancement`（機能追加）/ `bug`（不具合）/ `documentation`（資料）から選ぶ。
2. **ブランチを切る**: 最新の `main` から `<type>/#<issue番号>-<説明>` の名前で作る。説明は英小文字とハイフン（ケバブケース）で短く。
   - type: `feature`（機能追加）/ `fix`（不具合修正）/ `docs`（資料のみ）/ `refactor`（動作を変えない整理）/ `chore`（設定・依存関係など）
   - 例: `feature/#12-add-login`、`fix/#15-drag-drop-order`、`docs/#20-update-db-design`
   - `#` はシェルでコメント扱いになることがあるので、コマンドではブランチ名を必ず引用符で囲む（例: `git switch -c 'feature/#12-add-login'`）。
   - 1 ブランチ = 1 Issue。関係ない変更を混ぜない。
3. **コミット**: 作業ブランチ上でのみ行う。メッセージは Conventional Commits 形式 `<type>: <説明>` で、type は英語、説明は日本語で変更内容がわかるように書く。
   - type: `feat`（機能追加）/ `fix`（不具合修正）/ `docs`（資料）/ `refactor`（動作を変えない整理）/ `chore`（設定・依存関係など）/ `test`（テスト）/ `style`（見た目だけの整形）
   - 例: `feat: ログイン機能を追加`、`fix: ドラッグ後に並び順が崩れる不具合を修正`、`docs: API 仕様書を更新`
4. **PR を作る**: ブランチを push し `gh pr create` で PR を作る（テンプレートは `.github/pull_request_template.md`）。タイトルもコミットと同じ Conventional Commits 形式にする。本文に `Closes #issue番号` を入れ、マージ時に Issue が自動で閉じるようにする。PR を作ると GitHub Actions（`.github/workflows/ci.yml`）が、画面の lint・テスト・ビルドと、サーバーの `./gradlew check` を動かす。失敗したら直してからマージする。
5. **マージ**: ユーザーの確認を得てから行う。マージ後は作業ブランチを削除する。

`main` への直接 commit / push は禁止。GitHub の Ruleset（`protect-main`）で PR 必須・強制 push 禁止・ブランチ削除禁止にしてある。Claude Code では `.claude/hooks/guard-main.sh` が main 上の `git commit` と main への `git push` を止めるが、Codex にはこの仕組みがないので、commit・push の前に必ず `git branch --show-current` で main でないことを確かめる。GitHub Pages は `main` から公開しているため、PR がマージされた時点で反映される。

## 規約

- UI の文言は日本語、識別子は英語。
- ユーザー入力は `textContent` で挿入する（`innerHTML` は固定文字列のみ）。
- 品質のレビュー（資料と実装の食い違い、React・Spring Boot の決まった書き方、セキュリティ、アクセシビリティ、自動チェック）の観点と手順は、Claude Code のスキル `/quality-review`（[.claude/skills/quality-review/SKILL.md](.claude/skills/quality-review/SKILL.md)）にまとめてある。資料と実装が食い違ったときにどちらを正とするかの基準もここにある。
