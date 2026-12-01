# frozen_string_literal: true

require 'test_helper'

class AdminDashboard::UploadStatsTest < ActiveSupport::TestCase
  def setup
    @admin = users(:admin_user)
    @writer = users(:writer_user)
    @size = image_bytes.bytesize
  end

  test "全体の件数とバイト数" do
    create_upload(user: @writer, status: :completed)
    create_upload(user: @writer, status: :pending, created_at: 2.hours.ago)
    create_upload(user: @writer, status: :rejected)
    create_upload(user: @writer, status: :completed).discard!

    result = AdminDashboard::UploadStats.new.call
    assert_equal({ count: 1, bytes: @size }, result[:completed])
    assert_equal 1, result[:pending]
    assert_equal 1, result[:rejected]
    assert_equal 1, result[:deleted]
    assert_equal 1, result[:stale_pending]
    assert_equal Upload::QUOTA_BYTES, result[:quota_bytes]
  end

  test "ユーザ別は Upload.used_bytes と同じ数え方で、admin の上限は nil" do
    create_upload(user: @writer, status: :completed)
    create_upload(user: @writer, status: :pending)
    create_upload(user: @writer, status: :rejected)
    create_upload(user: @admin, status: :completed)

    top = AdminDashboard::UploadStats.new.call[:top_users]
    assert_equal [@writer.id, @admin.id], top.map { |r| r[:user_id] }
    writer_row = top.first
    assert_equal 2, writer_row[:count]
    assert_equal Upload.used_bytes(@writer), writer_row[:bytes]
    assert_equal Upload::QUOTA_BYTES, writer_row[:quota_bytes]
    assert_nil top.last[:quota_bytes]
  end

  test "日別は 30 日分を 0 埋めする" do
    create_upload(user: @writer, status: :completed)
    create_upload(user: @writer, status: :rejected)

    daily = AdminDashboard::UploadStats.new.call[:daily]
    assert_equal 30, daily.size
    assert_equal({ date: Date.current.iso8601, count: 2, bytes: @size }, daily.last)
    assert_equal 0, daily.first[:count]
  end
end
