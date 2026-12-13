# MOFE Backend

競技プログラミングプラットフォーム MOFE のバックエンド API。Rails 8.1 (API-only モード)、Ruby 4.0.10、MySQL 8.0 で構築している。

## 開発環境

開発には **Docker Compose** を使う。すべてのコマンド (rails, bundle, rake など) は**必ず** app コンテナ内で実行すること:

```sh
docker compose exec app <command>
```

### 環境の起動

```sh
docker compose up --build    # すべてのサービスをビルドして起動
docker compose up            # サービスを起動 (再ビルドなし)
docker compose down          # コンテナを停止して削除
```

### サービス

| サービス | イメージ    | ポート |
|----------|-------------|--------|
| app      | Ruby 4.0.10 | 3000   |
| db       | MySQL 8.0   | 3306   |
| seaweedfs | SeaweedFS (S3 互換、画像アップロード用) | 8333 |
| storage-init | aws-cli (バケットと CORS の初期化、起動時に一度だけ実行) | - |

開発用 DB のデフォルト認証情報は `root` / `password`。ホストは `db` (Docker ネットワーク内) または `127.0.0.1` (ホストから)。

画像アップロードの保存先は Active Storage のサービスで切り替える (development は `seaweedfs`、production は `r2`、test は Disk の `test`)。開発環境の S3 エンドポイントは app コンテナとホストのブラウザの両方から `http://s3.localhost:8333` で届く。詳細は README を参照。

### gem の変更

`compose.yaml` はプロジェクトディレクトリ (`.:/app`) しかマウントしていない。**`/usr/local/bundle` 用のボリュームはない**ため、起動中のコンテナ内で `bundle install` した gem はそのコンテナの書き込み可能レイヤーにしか存在せず、コンテナが再作成される (設定変更後の `docker compose up`、`docker compose down` など) と消える。gem はビルド時に `Dockerfile` 内の `bundle install` でインストールされる。

`Gemfile` または `Gemfile.lock` を編集したら、イメージを再ビルドする:

```sh
docker compose build app     # 新しい gem で app イメージを再ビルド
docker compose up -d app     # そのイメージからコンテナを再作成
```

`docker compose exec app bundle install` だけを実行すると、コンテナが再作成されるまでは動いているように見えるが、再作成後に `Could not find <gem> in locally installed gems (Bundler::GemNotFound)` で起動に失敗する。

## よく使うコマンド

以下のコマンドはすべて `docker compose exec app` を前に付けて実行する。

### データベース

```sh
bundle exec rails db:create      # データベースを作成
bundle exec rails db:migrate     # 未適用のマイグレーションを実行
bundle exec rails db:seed        # シードデータを投入
bundle exec rails db:reset       # drop → create → migrate → seed
```

seed (`db/seeds.rb`) は何度流してもよい。作るユーザーのパスワードはすべて `password`。

| 名前 | メールアドレス | ロール |
|---|---|---|
| `admin` | `admin@example.com` | admin |
| `writer` | `writer@example.com` | writer |
| `user1`〜`user5` | `user1@example.com`〜 | member |

- seed のユーザーはメールアドレスで探す。既にあれば、パスワードとロールを seed の値に戻す。
- 名前が他のアカウントに使われているときは、今の名前のまま残して警告を出す。そのときはその名前かメールアドレスでログインする。
- 本番環境では実行できないようにしている。

### テスト

Minitest (Rails デフォルト) を使う。fixture は `test/fixtures/` にある。

```sh
bundle exec rails test                         # 全テストを実行
bundle exec rails test test/models             # モデルのテストのみ
bundle exec rails test test/controllers        # コントローラのテストのみ
bundle exec rails test test/path/to/file.rb    # 特定のテストファイルを実行
bundle exec rails test test/path/to/file.rb:42 # 行番号を指定して特定のテストを実行
```

テストで GCS を使うもの (提出・コードテストなど) は、開発用の fake-gcs-server (`MOFE_GCS_ENDPOINT`、`host.docker.internal:4443`) が起動していないとモジュールの読み込みで落ちる。

test 環境の `cache_store` は `:memory_store` で、`test/test_helper.rb` が各テストの前に `Rails.cache.clear` している (レート制限をテストするため。`:null_store` だと制限が効かない)。

### キャッシュ

`Rails.cache` は production が Solid Cache (`config/cache.yml`。アプリと同じ MySQL の `solid_cache_entries` を使い、worker をまたいで共有される)、development と test が `:memory_store`。順位表のキャッシュと `rate_limit` のカウンタが入る。

### その他

```sh
bundle exec rails routes    # 全ルートを一覧表示
bundle exec rails console   # Rails コンソールを開く
bundle install              # gem の依存関係をインストール
```

## Git ブランチ命名

- メインブランチ: `master`
- feature ブランチ: `feature/#<issue番号>`

## アーキテクチャと規約

### API バージョニング

API には 2 つの名前空間がある:

- **`/api/`** (v1、レガシー) — JSON シリアライズに `ActiveModelSerializers` を使う。認可はコントローラ内で手動で行う。
- **`/v4/`** (現行) — シリアライズに `Blueprinter`、認可に `Pundit` を使う。**新しい API エンドポイントは v4 のパターンに従うこと。**

### 認証

Devise Token Auth。認証にはトークンヘッダー (`access-token`, `uid`, `client`, `expiry`) を使う。ベースコントローラは `DeviseTokenAuth::Concerns::SetUserByToken` を include している。

- `authenticate_user!` — ログインを要求する
- `authenticate_admin_user!` — admin ロールを要求する
- `current_user` — ログイン中の `User` を返す (`current_api_user` に委譲)

ログイン (`POST /api/auth/sign_in`)、サインアップ (`POST /api/auth`)、アカウント更新 (`PUT /api/auth`) は、devise_token_auth のコントローラを継承した `Api::Auth::SessionsController` / `Api::Auth::RegistrationsController` で処理する。コンテストの参加登録の `Api::RegistrationsController` とは別物。

#### メールアドレスの確認 (confirmable)

`User` は `:confirmable` を使う。新規登録は `Api::Auth::RegistrationsController#build_resource` で確認済みにする (確認メールなしで使える)。確認が要るのはメールアドレスの変更だけで、変更は `unconfirmed_email` に保留し、新しいアドレスに確認メールを送る。

- 確認のリンクは `GET /api/auth/confirmation` (`Api::Auth::ConfirmationsController`) で、開くと `MOFE_FRONTEND_URL/auth/confirmed` にリダイレクトする。リンクの `redirect_url` は書き換えられるので、`redirect_whitelist` にあるときだけ使う。
- メールのリンクの行き先は `config.x.frontend_url` (`MOFE_FRONTEND_URL`) と `config.x.api_url` (`MOFE_API_URL`)。production のデフォルトは `https://mofecoder.com` / `https://api.mofecoder.com`。
- メールアドレスとパスワードを変えると、元のアドレスに通知メールが届く (`send_email_changed_notification` / `send_password_change_notification`)。
- devise_token_auth は `devise_will_save_change_to_email?` を false にするので、validatable のメールの一意性の確認が働かない。`User` に自前の検証を足している。
- fixture のユーザーには `confirmed_at` が必要 (ないとログインできない)。

#### レート制限

Rails 標準の `rate_limit` を使い、カウントは `Rails.cache` に保存する (production は Solid Cache で、アプリと同じ MySQL の `solid_cache_entries` テーブル。puma の worker をまたいで共有される)。

| 対象 | 上限 | 単位 |
|---|---|---|
| ログイン | 10 回 / 3 分 | IP |
| サインアップ | 5 回 / 1 時間 | IP |
| アカウント更新 (`PUT /api/auth`) | 10 回 / 10 分 | IP |
| パスワードリセットの申請 (`Api::PasswordsController#create`) | 5 回 / 1 時間 | IP |
| パスワードの再設定 (`Api::PasswordsController#update`) | 10 回 / 1 時間 | IP |
| コンテストの参加登録 (`create` と `team` の合計) | 10 回 / 1 分 | ユーザー |

- 超えると 429 を返す。devise_token_auth の 3 つは `{ success: false, errors: [...] }`、それ以外は `render_api_error` の形式。
- 1 つのコントローラに `rate_limit` を複数書くときは、カウントが共有されないよう `name:` を付ける。
- アカウント更新は `check_current_password_before_update = :attributes` により、メールアドレス・パスワードの変更に現在のパスワードが必須。`name` は permit しない (名前の変更は `users#update` を通す)。
- 確認メールの再送 (`Api::Auth::ConfirmationsController#create`) は 5 回 / 1 時間 (IP)。コンテスト開催の申請 (`V4::ContestApplicationsController#create`) も 5 回 / 1 時間 (IP)。
- IP 単位の制限は `request.remote_ip` を使うので、前段のプロキシが `X-Forwarded-For` を渡している必要がある。

#### 入力サイズの上限

上限値は `Limits` (`app/models/limits.rb`) に集約し、フロントの `constants/limits.ts` と揃える。

| 対象 | 上限 | 超えたとき |
|---|---|---|
| 提出・コードテストのソース | 256 KiB (空、UTF-8 として不正なソースも不可) | 提出は 413 / 422、コードテストは 422 |
| テストケースの zip | 64 MiB、展開後 256 MiB、2000 ファイル | 413 / 422 |
| 質問・回答 | 255 文字 | 422 |
| お知らせ | 2000 文字 | 422 |
| 問題の解説 | 20000 文字 | 422 |

- 提出は `request.body.read(上限 + 1)` で読む。zip は申告サイズの合計と実際に読んだ量の両方を見る。
- `config/puma.rb` の `http_content_length_limit` (65 MiB) は zip の上限に合わせた値。puma は Rails より先に読まれるので `Limits` を参照できず、値を直書きしている。
- 提出の制限 (`check_submit_limit`) は、ロックの外で確認 → GCS にアップロード → `current_user.with_lock` の中で再確認して保存、の順。再確認で落ちたらソースを消して 425 を返す。

### 認可 (Pundit)

v4 コントローラで使う。`V4::ApplicationController` が `Pundit::Authorization` を include し、`after_action :verify_authorized` を呼んでいる。

- ポリシーは `app/policies/` に置く
- `ApplicationPolicy` はすべてのアクションをデフォルトで `false` にする (デフォルト拒否)
- 各ポリシーは `index?`, `show?`, `create?`, `update?`, `destroy?` と `Scope` クラスを定義する

### シリアライズ (Blueprinter)

v4 コントローラで使う。blueprint は `app/blueprints/` に置く。

- レスポンスの形ごとに `view` ブロックを定義する (例: `:problem`, `:problem_detail`)
- view の合成には `include_view` を使う
- ネストしたリソースには `association` を使う
- eager loading を指定するには field / association の `preload` オプションを使う

### 論理削除 (Discard)

すべてのモデルは `ApplicationRecord` 経由で `Discard::Model` を継承している。論理削除されたレコードは `deleted_at` カラムが非 null で、デフォルトスコープ (`kept`) から除外される。

- 論理削除には `record.discard` を使う (`record.destroy` は使わない)
- 復元には `record.undiscard` を使う
- 論理削除済みレコードも含めて検索するには `Model.with_discarded` を使う

### ユーザーロール

ユーザーのロールは enum で `:member`, `:writer`, `:admin` の 3 種類。

### エラー応答

`ApplicationController` の `render_api_error` / `render_validation_error` で `{ error: string, details?: {...} }` の形式で返す (devise_token_auth の `render_error` と名前が衝突するので `render_error` は使わない)。`render_404` / `render_500` に例外を渡しても、例外のメッセージ (SQL やクラス名が入りうる) は返さず既定のメッセージになる。文言を変えたいときは文字列を渡す。

### CORS

`config/initializers/cors.rb` の Rack::Cors で処理する (プリフライトも Rack::Cors が応答する)。許可する origin は `https://mofecoder.com` で、フロントの開発サーバー `http://localhost:8000` は development 環境だけで許可する。テストは `test/integration/cors_test.rb`。

### 順位表の BAN

`Contest#admin?` を満たす管理者だけが `/v4/contests/:contest_slug/standings_bans` で一覧取得 (GET)、参加者の除外 (POST、`user_name`)、解除 (DELETE、末尾に `/:id`) を行える。参加登録の確認には、管理者を自動的に含めない `Contest#participant?` を使う。解除時は同じ参加者を再度 BAN できるよう物理削除する。

`Standings::Builder` は凍結の有無にかかわらず、個人の行・該当チームメンバー・全員除外されたチームを集計前に除く。最初の AC・正解者数・挑戦者数・凍結中の提出数にも含めない。提出・質問・参加登録の権限には影響しない。

### 順位表の凍結

`contests.freeze_minutes` と `contests.unfreeze_at` (`Contest#frozen?` / `#results_public?`)。`Standings::Builder` の `view: :frozen` は凍結の開始より後の提出を結果に入れず、`frozen_count` だけを返す。`Standings::Cache` は view ごとにキーを分ける。凍結中は `results_public?` が false になり、他人の提出・提出のソースの公開 (`Api::ContestPolicy`、`Api::SubmissionPolicy`、`SubmissionPolicy`) が止まる。解説 (`Api::ContestPolicy#show_editorial?`、`EditorialPolicy`) は凍結に関係なく終了後に公開する。出題者・テスター・管理者は `Api::ContestPolicy#see_unfrozen_standings?` で凍結されていない順位表を見られる。

### コンテスト開催の申請

`ContestApplication` (`contest_applications`、共同管理者は `contest_application_admins`)。誰でも `POST /v4/contest_applications` で申請でき、サイト管理者の承認 (`ContestApplicationApprover`) でコンテストが作られ、申請者 (と共同管理者) がコンテスト管理者になり、申請者は writer になる。メールは `ContestApplicationMailer` (`deliver_later`)。

### 無効化している機能

- Slack 連携 (`Api::Slack::SlackController`、writer 権限の付与) は使っていないので、`config/routes.rb` のルートをコメントアウトしている。コントローラは残してある。
- writer 申請コードの発行 (`generate_writer_request_code`) は、Slack 連携とともに使わないので廃止した (`users.writer_request_code` の列は残してある)。writer の権限は、コンテスト開催の申請の承認で付く。

## 主なディレクトリ構成

```
app/
├── blueprints/         # Blueprinter シリアライザ (v4)
├── controllers/
│   ├── api/            # v1 API コントローラ (レガシー)
│   └── v4/             # v4 API コントローラ (新規コードはこちら)
├── models/             # ActiveRecord モデル
├── policies/           # Pundit 認可ポリシー
├── serializers/        # ActiveModelSerializers (レガシー、v1)
└── services/           # サービスオブジェクト
test/
├── controllers/        # コントローラのテスト
├── models/             # モデルのテスト
├── policies/           # ポリシーのテスト
└── fixtures/           # テスト用 fixture (YAML)
```
