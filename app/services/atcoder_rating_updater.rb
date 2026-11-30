# frozen_string_literal: true

require 'net/http'
require 'json'

# AtCoder の rating をまとめて取り直す。
# 進捗は Rails.cache に保存し、別プロセス (puma のワーカー) からも読めるようにする。
class AtcoderRatingUpdater
  STATUS_KEY = 'atcoder_rating_update'
  LOCK_KEY = 'atcoder_rating_update:lock'
  # プロセスが落ちてもロックが残り続けないよう期限を付ける
  LOCK_EXPIRES_IN = 1.hour
  INTERVAL_SECONDS = 2
  DEVELOPMENT_FETCH_SECONDS = 1

  class << self
    def status
      default_status.merge(Rails.cache.read(STATUS_KEY) || {})
    end

    # 更新を開始する。既に実行中なら false を返す
    def start!
      return false unless Rails.cache.write(LOCK_KEY, true, unless_exist: true, expires_in: LOCK_EXPIRES_IN)

      write_status(
        running: true,
        current: 0,
        total: target_users.count,
        failed: 0,
        started_at: Time.current,
        finished_at: nil
      )
      run_async
      true
    end

    def run_async
      Thread.new do
        Rails.application.executor.wrap { new.perform }
      end
    end

    # AtCoder のコンテスト履歴から最新の rating を取る (参加していなければ 0)。
    # development では AtCoder に問い合わせず、待つだけで nil を返す (rating は変えない)
    def fetch_rating(atcoder_id)
      if Rails.env.development?
        sleep(DEVELOPMENT_FETCH_SECONDS)
        return nil
      end

      uri = URI.parse("https://atcoder.jp/users/#{URI.encode_www_form_component(atcoder_id)}/history/json")
      res = Net::HTTP.get_response(uri)
      raise "AtCoder から取得できませんでした (#{res.code})" unless res.is_a?(Net::HTTPSuccess)

      # @type [Array[Hash]]
      obj = JSON.parse(res.body)
      obj.present? ? obj.last['NewRating'] : 0
    end

    def target_users
      User.where.not(atcoder_id: nil)
    end

    def write_status(**attrs)
      Rails.cache.write(STATUS_KEY, status.merge(attrs), expires_in: 1.day)
    end

    private

    def default_status
      { running: false, current: 0, total: 0, failed: 0, started_at: nil, finished_at: nil }
    end
  end

  def perform
    users = self.class.target_users.to_a
    self.class.write_status(total: users.size)
    failed = 0

    users.each_with_index do |user, i|
      sleep(INTERVAL_SECONDS) if i.positive?
      begin
        rating = self.class.fetch_rating(user.atcoder_id)
        user.update!(atcoder_rating: rating) unless rating.nil?
      rescue StandardError => e
        failed += 1
        Rails.logger.warn("[AtcoderRatingUpdater] user=#{user.id} atcoder_id=#{user.atcoder_id}: #{e.class}: #{e.message}")
      end
      self.class.write_status(current: i + 1, failed: failed)
    end
  ensure
    self.class.write_status(running: false, finished_at: Time.current)
    Rails.cache.delete(LOCK_KEY)
  end
end
