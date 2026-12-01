# frozen_string_literal: true

# 管理画面のダッシュボード: 画像アップロードの件数と保存量
module AdminDashboard
  class UploadStats
    include Helpers

    DAYS = 30
    TOP_USERS = 20
    BYTE_SIZE = 'active_storage_blobs.byte_size'

    def initialize(now: Time.current)
      @now = now
    end

    def call
      by_status = Upload.group(:status).count
      {
        completed: {
          count: by_status['completed'] || 0,
          bytes: Upload.completed.joins(file_attachment: :blob).sum(BYTE_SIZE).to_i
        },
        pending: by_status['pending'] || 0,
        rejected: by_status['rejected'] || 0,
        deleted: Upload.with_discarded.discarded.count,
        stale_pending: Upload.stale_pending.count,
        quota_bytes: Upload::QUOTA_BYTES,
        top_users: top_users,
        daily: daily
      }
    end

    private

    # Upload.used_bytes と同じ数え方（pending も予約として数え、rejected と削除済みは数えない）
    def top_users
      rows = Upload.where.not(status: :rejected)
                   .joins(file_attachment: :blob)
                   .group(:user_id)
                   .order(Arel.sql("SUM(#{BYTE_SIZE}) DESC"), :user_id)
                   .limit(TOP_USERS)
                   .pluck(:user_id, Arel.sql('COUNT(*)'), Arel.sql("SUM(#{BYTE_SIZE})"))
      users = User.where(id: rows.map(&:first)).index_by(&:id)
      rows.map do |user_id, count, bytes|
        user = users[user_id]
        {
          user_id: user_id,
          user_name: user&.name,
          role: user&.role,
          count: count,
          bytes: bytes.to_i,
          # admin は容量の上限が無い
          quota_bytes: user.nil? || user.admin? ? nil : Upload::QUOTA_BYTES
        }
      end
    end

    # 日ごとの件数（削除済み・rejected も含む。回数の制限と同じ数え方）と、
    # そのうち今も残っている completed の容量
    def daily
      dates = recent_dates(DAYS, @now)
      rows = Upload.with_discarded
                   .where(created_at: dates.first.in_time_zone..)
                   .left_joins(file_attachment: :blob)
                   .group(local_date_sql('uploads.created_at'))
                   .pluck(
                     local_date_sql('uploads.created_at'),
                     Arel.sql('COUNT(*)'),
                     Arel.sql("SUM(CASE WHEN uploads.status = 'completed' AND uploads.deleted_at IS NULL " \
                              "THEN COALESCE(#{BYTE_SIZE}, 0) ELSE 0 END)")
                   )
      by_date = rows.to_h { |date, count, bytes| [date.is_a?(Date) ? date : Date.parse(date.to_s), [count, bytes.to_i]] }
      dates.map do |date|
        count, bytes = by_date[date] || [0, 0]
        { date: date.iso8601, count: count, bytes: bytes }
      end
    end
  end
end
