# frozen_string_literal: true

# 入力サイズの上限。フロントの constants/limits.ts と揃える。
# config/puma.rb の http_content_length_limit (65 MiB) は MAX_ZIP_BYTES に合わせた値
module Limits
  # 問題の実行メモリ制限 (MB)
  MIN_MEMORY_LIMIT_MB = 512
  MAX_MEMORY_LIMIT_MB = 3072
  MEMORY_LIMIT_STEP_MB = 128

  # 提出・コードテストのソース (バイト)
  MAX_SOURCE_BYTES = 256 * 1024
  # テストケースの zip (アップロードされたファイル、バイト)
  MAX_ZIP_BYTES = 64 * 1024 * 1024
  # テストケースの zip を展開した後の合計 (バイト)
  MAX_ZIP_EXPANDED_BYTES = 256 * 1024 * 1024
  # テストケースの zip に入っているファイルの数
  MAX_ZIP_ENTRIES = 2000
  # 質問・回答 (文字)
  MAX_QUESTION_CHARS = 255
  MAX_ANSWER_CHARS = 255
  # お知らせ (文字)
  MAX_ANNOUNCEMENT_CHARS = 2000
  # 問題の解説 (文字)
  MAX_EDITORIAL_CHARS = 20_000
end
