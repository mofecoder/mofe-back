# frozen_string_literal: true

require 'test_helper'

class AdminDashboard::CodeTestStatsTest < ActiveSupport::TestCase
  def create_code_test(user:, source_size:, stdin: '', created_at: Time.current, status: 'OK')
    code_test = CodeTest.create!(user: user, lang: 'cpp23', path: CodeTest.make_path, status: status,
                                 standard_in: stdin, source_size: source_size)
    code_test.update_columns(created_at: created_at)
    code_test
  end

  test "バイト数を列ごとに合計し、source_size が無いものを数える" do
    # fixture: stdin "1 2\n"（4）、stdout "3\n"（2）、source_size なし
    create_code_test(user: users(:writer_user), source_size: 100, stdin: 'あ') # stdin 3 バイト

    result = AdminDashboard::CodeTestStats.new.call
    assert_equal 2, result[:total]
    assert_equal({ source: 100, stdin: 7, stdout: 2, stderr: 0, compile_error: 0, total: 109 }, result[:bytes])
    assert_equal 1, result[:unknown_source_size]
  end

  test "ユーザ別はバイト数の多い順" do
    writer = users(:writer_user)
    create_code_test(user: writer, source_size: 10)
    create_code_test(user: writer, source_size: 20)

    top = AdminDashboard::CodeTestStats.new.call[:top_users]
    assert_equal [writer.id, users(:member_user).id], top.map { |r| r[:user_id] }
    assert_equal({ user_id: writer.id, user_name: 'writer_test', count: 2, bytes: 30 }, top.first)
  end

  test "日別は 7 日分を 0 埋めし、期限が近いものと過ぎたものを数える" do
    CodeTest.delete_all
    user = users(:member_user)
    create_code_test(user: user, source_size: 1, created_at: 2.days.ago)
    create_code_test(user: user, source_size: 1, created_at: 6.days.ago - 1.hour)
    create_code_test(user: user, source_size: 1, created_at: 8.days.ago)

    result = AdminDashboard::CodeTestStats.new.call
    assert_equal 7, result[:daily].size
    assert_equal Date.current.iso8601, result[:daily].last[:date]
    assert_equal 1, result[:daily].find { |d| d[:date] == 2.days.ago.to_date.iso8601 }[:count]
    assert_equal 2, result[:daily].sum { |d| d[:count] }
    assert_equal 2, result[:expiring_soon]
    assert_equal 1, result[:expired]
  end
end
