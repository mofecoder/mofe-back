# frozen_string_literal: true

require 'test_helper'

class AdminDashboard::SubmissionStatsTest < ActiveSupport::TestCase
  def setup
    # fixture の提出は期間の外に出しておく
    Submission.update_all(created_at: 30.days.ago, updated_at: 30.days.ago)
    @now = Time.current
    @from = @now.beginning_of_hour - 2.hours
  end

  def create_submission(status:, created_at:, updated_at: created_at, lang: 'cpp23', **columns)
    submission = Submission.create!(user: users(:member_user), problem: problems(:writer_problem),
                                    path: "/submissions/#{SecureRandom.hex(4)}", status: status, lang: lang)
    submission.update_columns(created_at: created_at, updated_at: updated_at, **columns)
    submission
  end

  def stats(hours: 3)
    AdminDashboard::SubmissionStats.new(hours: hours, now: @now).call
  end

  test "hours は 1〜168 に丸め、デフォルトは 24" do
    assert_equal 24, AdminDashboard::SubmissionStats.new.hours
    assert_equal 168, AdminDashboard::SubmissionStats.new(hours: '9999').hours
    assert_equal 1, AdminDashboard::SubmissionStats.new(hours: '-3').hours
  end

  test "hourly は 1 時間ごとに提出数とジャッジ数を数え、空いた時間は 0 で埋める" do
    create_submission(status: 'AC', created_at: @from + 1.minute, updated_at: @from + 2.minutes)
    create_submission(status: 'WJ', created_at: @from + 3.minutes)
    create_submission(status: 'WA', created_at: @from + 2.hours + 1.second, updated_at: @from + 2.hours + 2.seconds)

    hourly = stats[:hourly]
    assert_equal 3, hourly.size
    assert_equal [@from, @from + 1.hour, @from + 2.hours].map { |t| t.iso8601(3) }, hourly.map { |h| h[:hour] }
    assert_equal [2, 0, 1], hourly.map { |h| h[:submitted] }
    assert_equal [1, 0, 1], hourly.map { |h| h[:judged] }
  end

  test "ステータス別・言語別・worker 別に数える" do
    create_submission(status: 'AC', created_at: @from, judge_worker: 'worker-alive')
    create_submission(status: 'IE', created_at: @from, judge_worker: 'worker-alive', judge_attempts: 3)
    create_submission(status: 'AC', created_at: @from, lang: 'python')

    result = stats
    assert_equal [{ status: 'AC', count: 2 }, { status: 'IE', count: 1 }], result[:by_status]
    assert_equal({ lang: 'cpp23', name: Language.find_by_lang('cpp23')['name'], legacy: false, count: 2 },
                 result[:by_language].first)
    assert_equal [{ worker: 'worker-alive', hostname: 'judge-1', count: 2, ie: 1 },
                  { worker: nil, hostname: nil, count: 1, ie: 0 }], result[:by_worker]
    assert_equal 1, result[:recent_ie].size
    assert_equal 'active-contest', result[:recent_ie].first[:contest_slug]
    assert_equal 3, result[:recent_ie].first[:judge_attempts]
  end

  test "wait はジャッジを終えた提出の待ち時間の平均と分位点" do
    [1, 2, 3, 4, 10].each do |sec|
      create_submission(status: 'AC', created_at: @from, updated_at: @from + sec.seconds)
    end
    create_submission(status: 'WJ', created_at: @from)

    wait = stats[:wait]
    assert_equal 5, wait[:count]
    assert_in_delta 4.0, wait[:average_sec]
    assert_in_delta 3.0, wait[:p50_sec]
    assert_in_delta 4.0, wait[:p95_sec]
  end

  test "提出が無ければ wait は nil" do
    assert_equal({ count: 0, average_sec: nil, p50_sec: nil, p95_sec: nil }, stats[:wait])
  end
end
