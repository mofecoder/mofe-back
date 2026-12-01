# frozen_string_literal: true

# 管理画面のダッシュボードの集計で共通に使うもの。
#
# レスポンスはフロントの $api がキーを camelCase にするので、ステータスや言語などの値をキーにした
# Hash は使わず、{ status: 'WJ', count: 3 } のような配列で返す。
module AdminDashboard
  module Helpers
    private

    def iso(time)
      time&.iso8601(3)
    end

    # DB の時刻は UTC で入っている。アプリのタイムゾーン（Asia/Tokyo）の日付で group するための SQL。
    # MySQL のタイムゾーン表が無くても動くよう、オフセットで変換する
    def local_date_sql(column)
      Arel.sql("DATE(CONVERT_TZ(#{column}, '+00:00', '#{Time.zone.now.formatted_offset}'))")
    end

    # 今日を含む days 日分の日付（古い順）
    def recent_dates(days, now)
      today = now.in_time_zone.to_date
      ((today - (days - 1))..today).to_a
    end

    # { 日付 => 値 } を days 日分に並べ、無い日は 0 で埋める
    def fill_days(dates, counts)
      dates.map { |date| [date, counts[date] || counts[date.to_s] || 0] }
    end

    # group(...).count の結果を [{ key => 値, count: n }] にする（件数の多い順）
    def count_rows(counts, key)
      counts.sort_by { |value, count| [-count, value.to_s] }.map { |value, count| { key => value, count: count } }
    end

    # users.name を引く
    def user_names(ids)
      User.where(id: ids.compact.uniq).pluck(:id, :name).to_h
    end
  end
end
