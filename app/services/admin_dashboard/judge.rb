# frozen_string_literal: true

# 管理画面のダッシュボード: ジャッジの状況（worker、キュー、詰まり、アラート）
module AdminDashboard
  class Judge
    include Helpers

    # 詰まり一覧の各区分で返す最大件数
    STUCK_LIMIT = 50
    # この回数以上 lease を取られたジャッジ中の提出は、worker が落ちて再試行されている
    RETRYING_ATTEMPTS = 2
    # 旧ジャッジの CP / WIP がこれより長く更新されていなければ取り残し（cutover.md の Q3）
    LEGACY_STALE_AFTER = 1.hour
    # 最古の待ちがこれより古ければアラートを出す
    WAITING_WARN_AFTER = 5.minutes
    # これより前に止まった worker は一覧に出さない（worker は起動のたびに行を作るので溜まっていく）
    WORKER_VISIBLE_WITHIN = 1.day

    def initialize(now: Time.current)
      @now = now
    end

    def call
      @oldest_waiting_at = Submission.where(status: 'WJ', judge_token: nil).minimum(:updated_at)
      workers = build_workers
      queue = build_queue
      stuck = build_stuck
      {
        now: iso(@now),
        workers: workers,
        queue: queue,
        stuck: stuck,
        alerts: build_alerts(workers, queue, stuck)
      }
    end

    private

    def build_workers
      running = Hash.new(0)
      [Submission, CodeTest].each do |model|
        model.where.not(judge_token: nil).group(:judge_worker).count.each { |id, n| running[id] += n }
      end
      judged = Submission.where.not(status: Submission::JUDGING_STATUSES)
                         .where(updated_at: (@now - 1.hour)..)
                         .where.not(judge_worker: nil)
                         .group(:judge_worker).count

      rows = JudgeWorker.where(heartbeat_at: (@now - WORKER_VISIBLE_WITHIN)..).to_a
      rows.sort_by { |w| [w.alive?(@now) ? 0 : 1, w.hostname, w.id] }.map do |w|
        {
          id: w.id,
          hostname: w.hostname,
          image_tag: w.image_tag,
          cpu_model: w.cpu_model,
          slots: w.slots,
          bench_ms: w.bench_ms,
          accepting: w.accepting,
          started_at: iso(w.started_at),
          heartbeat_at: iso(w.heartbeat_at),
          alive: w.alive?(@now),
          running: running[w.id],
          judged_last_hour: judged[w.id] || 0
        }
      end
    end

    def build_queue
      judging = Submission.where(status: Submission::JUDGING_STATUSES)
      by_status = judging.group(:status).count
      leased = judging.where.not(judge_token: nil).count

      by_judge = { legacy: 0, current: 0 }
      judging.group(:lang).count.each do |lang, n|
        by_judge[Language.legacy?(lang) ? :legacy : :current] += n
      end

      code_tests = CodeTest.pending.group(:status).count

      {
        submissions: {
          by_status: Submission::JUDGING_STATUSES.map { |s| { status: s, count: by_status[s] || 0 } },
          total: by_status.values.sum,
          leased: leased,
          unleased: by_status.values.sum - leased,
          by_judge: by_judge
        },
        code_tests: {
          by_status: CodeTest::PENDING.map { |s| { status: s, count: code_tests[s] || 0 } },
          total: code_tests.values.sum
        },
        # judge の queue_snapshot と同じ基準（lease を取られていない WJ の updated_at）
        oldest_waiting_at: iso(@oldest_waiting_at)
      }
    end

    def build_stuck
      {
        lease_expired: stuck_list(
          Submission.where.not(judge_token: nil).where(lease_until: ...@now),
          order: { lease_until: :asc }
        ),
        retrying: stuck_list(
          Submission.where(status: Submission::JUDGING_STATUSES).where(judge_attempts: RETRYING_ATTEMPTS..),
          order: { judge_attempts: :desc, id: :asc }
        ),
        legacy_stale: stuck_list(
          Submission.where(judge_token: nil, status: %w[CP WIP]).where(updated_at: ...(@now - LEGACY_STALE_AFTER)),
          order: { updated_at: :asc }
        )
      }
    end

    STUCK_COLUMNS = {
      id: 'submissions.id',
      status: 'submissions.status',
      lang: 'submissions.lang',
      judge_worker: 'submissions.judge_worker',
      judge_attempts: 'submissions.judge_attempts',
      lease_until: 'submissions.lease_until',
      created_at: 'submissions.created_at',
      updated_at: 'submissions.updated_at',
      contest_slug: 'contests.slug',
      problem_position: 'problems.position',
      problem_name: 'problems.name',
      user_name: 'users.name'
    }.freeze
    private_constant :STUCK_COLUMNS

    # 件数と、リンクできるよう contest の slug を付けた先頭 STUCK_LIMIT 件
    def stuck_list(scope, order:)
      items = scope.left_joins(:user, problem: :contest)
                   .order(Arel.sql(order.map { |column, dir| "submissions.#{column} #{dir.upcase}" }.join(', ')))
                   .limit(STUCK_LIMIT)
                   .pluck(*STUCK_COLUMNS.values.map { |c| Arel.sql(c) })
                   .map { |values| format_stuck(STUCK_COLUMNS.keys.zip(values).to_h) }
      { count: scope.count, items: items }
    end

    def format_stuck(row)
      row.merge(
        lease_until: iso(row[:lease_until]),
        created_at: iso(row[:created_at]),
        updated_at: iso(row[:updated_at])
      )
    end

    def build_alerts(workers, queue, stuck)
      alerts = []
      alive = workers.select { |w| w[:alive] }
      new_judge_work = queue[:submissions][:by_judge][:current] + queue[:code_tests][:total]

      if alive.empty?
        # 新しいジャッジの仕事が無ければ（旧ジャッジだけで運用しているときなど）すぐには困らない
        alerts << alert(new_judge_work.positive? ? 'error' : 'warning', '生きている worker がありません。')
      elsif alive.none? { |w| w[:accepting] }
        alerts << alert('error', 'accepting な worker がありません。')
      end

      oldest = @oldest_waiting_at
      if oldest && oldest < @now - WAITING_WARN_AFTER
        minutes = ((@now - oldest) / 60).floor
        alerts << alert('warning', "ジャッジ待ちの提出が #{minutes} 分以上待っています。")
      end

      if stuck[:lease_expired][:count].positive?
        alerts << alert('warning', "lease が切れた提出が #{stuck[:lease_expired][:count]} 件あります。")
      end
      if stuck[:retrying][:count].positive?
        alerts << alert('warning', "#{RETRYING_ATTEMPTS} 回以上再試行されている提出が #{stuck[:retrying][:count]} 件あります。")
      end
      if stuck[:legacy_stale][:count].positive?
        alerts << alert('warning', "旧ジャッジで 1 時間以上止まっている提出が #{stuck[:legacy_stale][:count]} 件あります。")
      end
      alerts
    end

    def alert(level, message)
      { level: level, message: message }
    end
  end
end
