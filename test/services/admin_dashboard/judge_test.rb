# frozen_string_literal: true

require 'test_helper'

class AdminDashboard::JudgeTest < ActiveSupport::TestCase
  def setup
    @problem = problems(:writer_problem)
    @member = users(:member_user)
  end

  def create_submission(status:, lang: 'cpp23', **columns)
    submission = Submission.create!(user: @member, problem: @problem, path: "/submissions/#{SecureRandom.hex(4)}",
                                    status: status, lang: lang)
    submission.update_columns(**columns) if columns.any?
    submission
  end

  def token
    SecureRandom.alphanumeric(26)
  end

  test "heartbeat が 90 秒以内の worker だけを生きているとする" do
    workers = AdminDashboard::Judge.new.call[:workers].index_by { |w| w[:id] }
    assert workers['worker-alive'][:alive]
    refute workers['worker-dead'][:alive]
    # 生きているものが先
    assert_equal 'worker-alive', AdminDashboard::Judge.new.call[:workers].first[:id]

    judge_workers(:alive_worker).update_columns(heartbeat_at: 91.seconds.ago)
    refute AdminDashboard::Judge.new.call[:workers].find { |w| w[:id] == 'worker-alive' }[:alive]
  end

  test "1 日より前に止まった worker は出さない" do
    judge_workers(:dead_worker).update_columns(heartbeat_at: 2.days.ago)
    ids = AdminDashboard::Judge.new.call[:workers].map { |w| w[:id] }
    assert_equal ['worker-alive'], ids
  end

  test "running は lease 中の提出とコードテストを worker ごとに数える" do
    create_submission(status: 'WIP', judge_token: token, judge_worker: 'worker-alive', lease_until: 1.minute.from_now)
    code_test = CodeTest.create!(user: @member, lang: 'cpp23', path: CodeTest.make_path, status: 'WIP')
    code_test.update_columns(judge_token: token, judge_worker: 'worker-alive', lease_until: 1.minute.from_now)
    create_submission(status: 'AC', judge_worker: 'worker-alive')

    worker = AdminDashboard::Judge.new.call[:workers].find { |w| w[:id] == 'worker-alive' }
    assert_equal 2, worker[:running]
    assert_equal 1, worker[:judged_last_hour]
  end

  test "キューをステータスごと、lease の有無、新旧のジャッジ別に数える" do
    create_submission(status: 'WJ', lang: 'cpp23')
    create_submission(status: 'WIP', lang: 'cpp23', judge_token: token, judge_worker: 'worker-alive',
                      lease_until: 1.minute.from_now)
    legacy_lang = Language.all.find { |l| l['legacy'] }['key']
    create_submission(status: 'CP', lang: legacy_lang)

    queue = AdminDashboard::Judge.new.call[:queue]
    counts = queue[:submissions][:by_status].to_h { |r| [r[:status], r[:count]] }
    assert_equal({ 'WJ' => 1, 'WR' => 0, 'CP' => 1, 'WIP' => 1 }, counts)
    assert_equal 1, queue[:submissions][:leased]
    assert_equal 2, queue[:submissions][:unleased]
    assert_equal({ legacy: 1, current: 2 }, queue[:submissions][:by_judge])
    assert_not_nil queue[:oldest_waiting_at]
  end

  test "lease 切れ・再試行中・旧ジャッジの取り残しを contest の slug 付きで返す" do
    expired = create_submission(status: 'WIP', judge_token: token, judge_worker: 'worker-dead',
                                lease_until: 1.minute.ago, judge_attempts: 1)
    create_submission(status: 'WIP', judge_token: token, judge_worker: 'worker-alive',
                      lease_until: 1.minute.from_now)
    retrying = create_submission(status: 'WJ', judge_attempts: 2)
    stale = create_submission(status: 'CP', updated_at: 2.hours.ago)
    create_submission(status: 'CP', updated_at: 10.minutes.ago)

    stuck = AdminDashboard::Judge.new.call[:stuck]
    assert_equal [expired.id], stuck[:lease_expired][:items].map { |r| r[:id] }
    assert_equal 1, stuck[:lease_expired][:count]
    assert_equal 'active-contest', stuck[:lease_expired][:items].first[:contest_slug]
    assert_equal 'member_test', stuck[:lease_expired][:items].first[:user_name]
    assert_equal [retrying.id], stuck[:retrying][:items].map { |r| r[:id] }
    assert_equal [stale.id], stuck[:legacy_stale][:items].map { |r| r[:id] }
  end

  test "生きている worker が無ければアラートを出す" do
    judge_workers(:alive_worker).update_columns(heartbeat_at: 5.minutes.ago)
    create_submission(status: 'WJ', lang: 'cpp23')

    alerts = AdminDashboard::Judge.new.call[:alerts]
    assert_includes alerts, { level: 'error', message: '生きている worker がありません。' }
  end

  test "受け付け中の worker が無い・待ちが長いときもアラートを出す" do
    judge_workers(:alive_worker).update_columns(accepting: false)
    create_submission(status: 'WJ', updated_at: 10.minutes.ago)

    messages = AdminDashboard::Judge.new.call[:alerts].map { |a| a[:message] }
    assert_includes messages, 'accepting な worker がありません。'
    assert(messages.any? { |m| m.include?('分以上待っています') })
  end

  test "問題が無ければアラートは空" do
    assert_empty AdminDashboard::Judge.new.call[:alerts]
  end
end
