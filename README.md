# MOFE Backend

## How to run

Ruby version: 4.0.2

Run this commands:
```shell script

# If not installed:
$ gem install bundler

$ bundle install
$ bundle exec rails server -b 0.0.0.0 -p 4000 -e development 
```

Access to http://localhost:4000

## Rules
ブランチ名は、 feature/#(Issue Number)

## 問題ごとのメモリ制限

`/api/problems` と `/v4/problems` の作成・更新では `problem.execution_memory_limit` に、512〜3072 MB の範囲で 128 MB 刻みの整数を指定できる。作成時の既定値は 1024 MB。更新時に省略すると保存済みの値を維持する。問題詳細と `/api/contests/:slug/tasks/:task_slug` のレスポンスには `execution_memory_limit` が入る。

通常・カスタム checker・インタラクティブの提出は、再ジャッジも含めてジャッジ時点の問題設定を使う。1024 MB は従来の 1,024,000 KiB、それ以外は設定値 × 1,048,576 バイトとしてワーカーが扱う。保存済みの提出結果の `execution_memory` は引き続き KB 単位で、コードテストは従来の固定上限を使う。

旧ジャッジに配送される言語では、1024 MB 以外の問題の提出と再ジャッジを 422 で拒否する。`details.legacy_submission_count` に対象件数を文字列の配列で返し、一括再ジャッジでは全件の結果をそのまま維持する。1024 MB の問題には、旧言語の `WJ`・`WR`・`CP`・`WIP` の提出が残っている間は別の値を設定できない。

開発環境で設定を変更できるようにするには `MOFE_JUDGE_LANGUAGES=both MOFE_PROBLEM_MEMORY_LIMIT_EDITABLE=true docker compose up -d app` を実行する。言語モードが `old` の場合は編集が無効になる。編集の可否は `GET /api/problems/settings` の `execution_memory_limit_editable` に反映される。

### 開発 DB のスキーマをジャッジ側へ渡す

このリポジトリで `docker compose up -d --build` で開発環境を起動し、`docker compose exec -T app bundle exec rails db:migrate` を実行する。`backend-db-1` を起動したまま、ジャッジリポジトリのルートで `tools/dump-schema.sh` を実行すると `tests/schema/schema.sql` が更新される。

ジャッジの `compose.test.yaml` はデータディレクトリの初期化時に `tests/schema/schema.sql` を読み込む。新しいスキーマを反映したテスト DB で `SHOW COLUMNS FROM problems LIKE 'execution_memory_limit'` を確認し、`DATABASE_URL` をその DB に向けて `cargo sqlx prepare -- --all-targets` を実行する。

### 段階 3 での解禁とロールバック

1. `20261212000000_add_execution_memory_limit_to_problems.rb` の migration を先行適用し、`MOFE_PROBLEM_MEMORY_LIMIT_EDITABLE` を無効のまま Web の受付制御を全インスタンスに配布する。`MOFE_JUDGE_LANGUAGES=both` と Rust worker の `legacy_judge=true` で並行運用を続ける。
2. 全 Rust worker と自動再起動・増設時の起動設定を更新する。未対応の Rust worker が受注しないこと、ホスト別メモリ予算とランタイムのヒープ設定を確認する。最初の対応イメージタグとコミットをジャッジ側の `docs/go-judge/deploy.md` に記録する。旧ジャッジ（`legacy/coexist`）は 1024 MB 固定で稼働させる。
3. Web の全インスタンスで `MOFE_PROBLEM_MEMORY_LIMIT_EDITABLE=true` を設定して解禁する。段階 4 で Rust worker が旧言語の過去提出を扱う構成に切り替えたら、実際の配送先に合わせて旧言語の追加制限を解除する。

ロールバック時は `MOFE_PROBLEM_MEMORY_LIMIT_EDITABLE=false` で設定変更を止める。旧言語の受付制御は継続する。対象の `judge_workers.accepting` を `false` にし、反映と処理中ジョブの完了を確認してから停止する。1024 MB 以外の設定が残る間は対応版のタグと設定を確認した上で受付を再開し、対応版が用意できなければ停止を維持する。保存済み設定と提出結果は保持する。

ランタイムの設定を変更した場合は、ジャッジ側で生成した `languages.json` を `tools/sync-languages.sh <backend のパス>` で同期する。`/languages` の実行コマンドはメモリのプレースホルダーを含む形式で公開する。実行専用の環境変数は公開対象外とする。

## 画像アップロード (開発環境)

問題文などに貼る画像は、本番では Cloudflare R2 に、開発環境では S3 互換の [SeaweedFS](https://github.com/seaweedfs/seaweedfs) に保存する。ブラウザが署名付き URL でストレージへ直接 PUT し、Rails は画像を中継しない。

### 起動

```shell script
$ docker compose up
```

`seaweedfs` (S3 互換ストレージ) と `storage-init` (初期化) も一緒に起動する。`storage-init` は起動のたびに次を行うので、手作業は要らない (何度実行しても同じ状態になる)。

- バケット `mofe-dev` を作成する (作成済みなら何もしない)
- CORS を設定する (`http://localhost:8000` からの PUT / GET を許可。設定は `docker/seaweedfs/cors.json`)

匿名の読み取りは `docker/seaweedfs/s3.json` の `anonymous` で許可している。アクセスキーは開発専用の固定値 (`mofe-dev-access-key` / `mofe-dev-secret-key`)。

### URL

| 用途 | URL |
|------|-----|
| S3 API (Rails とブラウザの PUT) | `http://s3.localhost:8333` |
| 画像の公開 URL | `http://s3.localhost:8333/mofe-dev/<blob の key>` |

署名付き URL には Host が含まれるため、app コンテナとホストのブラウザの両方から同じ名前で届く `s3.localhost` を使っている (コンテナ内では compose のネットワークエイリアス、ホストでは `*.localhost` がループバックに解決される)。ブラウザで `s3.localhost` が引けない場合は `/etc/hosts` に次を追加する。

```
127.0.0.1 s3.localhost
```

### API

`/v4/uploads` (writer / admin のみ)。

1. `POST /v4/uploads` に `{ upload: { filename, content_type, byte_size, checksum } }` を送る (`checksum` は MD5 の Base64)
2. 返ってきた `direct_upload.url` に、`direct_upload.headers` (`{ name, value }` の配列) を付けてファイルを PUT する
3. `POST /v4/uploads/:id/complete` で完了を通知する。サイズと形式を確かめ、申告と違えば削除して 422 を返す

制限は、PNG / JPEG / GIF / WebP、1 ファイル 5 MB、1 ユーザーあたり 30 枚/時・100 枚/日・合計 1 GB (admin は回数と容量が無制限)。

### 掃除

完了しなかったアップロードと、どこにも付いていない blob をストレージから削除する。

```shell script
$ docker compose exec app bin/rails uploads:cleanup
```

7 日より古いコードテストを、source バケットのソースとあわせて削除する。本番では 1 日 1 回 cron で流す。

```shell script
$ docker compose exec app bin/rails code_tests:cleanup
```
