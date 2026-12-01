# frozen_string_literal: true

# 管理画面のダッシュボード: コードテストの件数と保存量
#
# ソースは GCS（source バケット）にあり、サイズだけを code_tests.source_size に記録している。
# 標準入出力などは DB にある。code_tests は 7 日分しか残らないので、LENGTH で数えても重くない
module AdminDashboard
  class CodeTestStats
    include Helpers

    DAYS = 7
    TOP_USERS = 20
    # 保持期限までこの時間以内のものを「もうすぐ消える」として数える
    EXPIRING_WITHIN = 24.hours

    # 列ごとのバイト数（LENGTH は MySQL ではバイト数）
    BYTE_COLUMNS = {
      source: 'COALESCE(source_size, 0)',
      stdin: 'COALESCE(LENGTH(standard_in), 0)',
      stdout: 'COALESCE(LENGTH(standard_out), 0)',
      stderr: 'COALESCE(LENGTH(standard_error), 0)',
      compile_error: 'COALESCE(LENGTH(compile_error), 0)'
    }.freeze
    ROW_BYTES = BYTE_COLUMNS.values.join(' + ')

    def initialize(now: Time.current)
      @now = now
    end

    def call
      {
        total: CodeTest.count,
        by_status: count_rows(CodeTest.group(:status).count, :status),
        bytes: bytes,
        unknown_source_size: CodeTest.where(source_size: nil).count,
        daily: daily,
        # 保持期限（作成から 7 日）まで 24 時間以内のもの。期限を過ぎて cleanup を待っているものも含む
        expiring_soon: CodeTest.where(created_at: ...(@now - CodeTest::RETENTION + EXPIRING_WITHIN)).count,
        # 期限を過ぎたのに残っているもの（code_tests:cleanup が動いていれば 0 に近い）
        expired: CodeTest.where(created_at: ...(@now - CodeTest::RETENTION)).count,
        top_users: top_users
      }
    end

    private

    def bytes
      sums = CodeTest.pick(*BYTE_COLUMNS.values.map { |sql| Arel.sql("SUM(#{sql})") })
      result = BYTE_COLUMNS.keys.zip(Array(sums).map(&:to_i)).to_h
      result.merge(total: result.values.sum)
    end

    def daily
      dates = recent_dates(DAYS, @now)
      counts = CodeTest.where(created_at: dates.first.in_time_zone..)
                       .group(local_date_sql('created_at')).count
      counts = counts.transform_keys { |d| d.is_a?(Date) ? d : Date.parse(d.to_s) }
      fill_days(dates, counts).map { |date, n| { date: date.iso8601, count: n } }
    end

    def top_users
      rows = CodeTest.group(:user_id)
                     .order(Arel.sql("SUM(#{ROW_BYTES}) DESC"), :user_id)
                     .limit(TOP_USERS)
                     .pluck(:user_id, Arel.sql('COUNT(*)'), Arel.sql("SUM(#{ROW_BYTES})"))
      names = user_names(rows.map(&:first))
      rows.map do |user_id, count, bytes|
        { user_id: user_id, user_name: names[user_id], count: count, bytes: bytes.to_i }
      end
    end
  end
end
