# frozen_string_literal: true

# コードテスト（コンテストの中で、ソースと標準入力を渡して1回だけ実行する）
#
# Rails が status = WJ で作り、judge の worker が CP → WIP → OK / CE / TLE / MLE / OLE / RE / IE にする。
# 時間とメモリの制限は worker が固定で持つ。リジャッジはしない。
# standard_out / standard_error は worker が先頭 100,000 文字を書き、元のバイト数を stdout_size /
# stderr_size に書く（NULL は不明）。CE のときは compile_error だけが入る。
#
# 7 日より古い行は code_tests:cleanup で消す（物理削除）。論理削除の列が無いので、
# ApplicationRecord（default_scope が kept）ではなく ActiveRecord::Base を継承する。
class CodeTest < ActiveRecord::Base
  PENDING = %w[WJ CP WIP].freeze
  MAX_STDIN_CHARS = 100_000
  RETENTION = 7.days
  # 提出のソース（submit_sources/）と分ける
  PATH_PREFIX = 'code_test_sources/'

  belongs_to :user
  belongs_to :contest, optional: true

  validates :lang, :path, :status, presence: true
  validates :standard_in, length: { maximum: MAX_STDIN_CHARS }
  # NULL は不明 (バックフィル前の行)
  validates :source_size, numericality: { greater_than: 0, less_than_or_equal_to: Limits::MAX_SOURCE_BYTES }, allow_nil: true

  scope :pending, -> { where(status: PENDING) }
  scope :expired, -> { where(created_at: ...RETENTION.ago) }

  def self.make_path
    "#{PATH_PREFIX}#{SecureRandom.uuid}"
  end

  def pending?
    PENDING.include?(status)
  end
end
