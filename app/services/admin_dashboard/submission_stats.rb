# frozen_string_literal: true

# 管理画面のダッシュボード: 直近 hours 時間の提出の統計
#
# ジャッジが終わった時刻の列は無いので、最終ステータスの提出の updated_at をジャッジの時刻の目安にする
# （リジャッジや公開設定の変更でも更新されるので、ジャッジ数や待ち時間は伸びることがある）
module AdminDashboard
  class SubmissionStats
    include Helpers

    DEFAULT_HOURS = 24
    MAX_HOURS = 168
    RECENT_IE_LIMIT = 20

    attr_reader :hours

    def initialize(hours: nil, now: Time.current)
      @hours = (hours.presence || DEFAULT_HOURS).to_i.clamp(1, MAX_HOURS)
      @now = now
      # 今の時間帯を含めて hours 個の 1 時間の枠
      @from = now.beginning_of_hour - (@hours - 1).hours
    end

    def call
      {
        hours: @hours,
        from: iso(@from),
        to: iso(@now),
        hourly: hourly,
        by_status: count_rows(created.group(:status).count, :status),
        by_language: by_language,
        by_worker: by_worker,
        wait: wait,
        recent_ie: recent_ie
      }
    end

    private

    # 期間内に作られた提出
    def created
      Submission.where(created_at: @from..)
    end

    # 期間内に作られてジャッジを終えた提出
    def finished
      created.where.not(status: Submission::JUDGING_STATUSES)
    end

    # DB の時刻は UTC。1 時間ごとの枠は UTC の時刻の文字列で group して突き合わせる
    # （Asia/Tokyo は UTC と時単位でずれるだけなので、枠の境目は同じになる）
    HOUR_FORMAT = '%Y-%m-%d %H:00:00'
    private_constant :HOUR_FORMAT

    def hour_sql(column)
      Arel.sql("DATE_FORMAT(submissions.#{column}, '#{HOUR_FORMAT}')")
    end

    def hourly
      submitted = created.group(hour_sql(:created_at)).count
      judged = Submission.where.not(status: Submission::JUDGING_STATUSES)
                         .where(updated_at: @from..)
                         .group(hour_sql(:updated_at)).count

      Array.new(@hours) do |i|
        hour = @from + i.hours
        key = hour.utc.strftime(HOUR_FORMAT)
        { hour: iso(hour), submitted: submitted[key] || 0, judged: judged[key] || 0 }
      end
    end

    def by_language
      created.group(:lang).count.sort_by { |lang, n| [-n, lang] }.map do |lang, n|
        language = Language.find_by_lang(lang)
        { lang: lang, name: language&.dig('name') || lang, legacy: Language.legacy?(lang), count: n }
      end
    end

    # judge_worker が NULL は旧ジャッジ（またはまだジャッジしていない）
    def by_worker
      counts = created.group(:judge_worker, :status).count
      rows = Hash.new { |h, k| h[k] = { count: 0, ie: 0 } }
      counts.each do |(worker, status), n|
        rows[worker][:count] += n
        rows[worker][:ie] += n if status == 'IE'
      end
      hostnames = JudgeWorker.where(id: rows.keys.compact).pluck(:id, :hostname).to_h
      rows.sort_by { |worker, r| [-r[:count], worker.to_s] }.map do |worker, r|
        { worker: worker, hostname: hostnames[worker], count: r[:count], ie: r[:ie] }
      end
    end

    def wait
      seconds = Arel.sql('TIMESTAMPDIFF(MICROSECOND, submissions.created_at, submissions.updated_at) / 1000000')
      count = finished.count
      return { count: 0, average_sec: nil, p50_sec: nil, p95_sec: nil } if count.zero?

      percentile = lambda do |p|
        finished.order(seconds).offset(((count - 1) * p).floor).limit(1).pluck(seconds).first&.to_f
      end
      {
        count: count,
        average_sec: finished.average(seconds)&.to_f,
        p50_sec: percentile.call(0.5),
        p95_sec: percentile.call(0.95)
      }
    end

    def recent_ie
      created.where(status: 'IE')
             .left_joins(:user, problem: :contest)
             .order(id: :desc)
             .limit(RECENT_IE_LIMIT)
             .pluck(Arel.sql('submissions.id'), Arel.sql('contests.slug'), Arel.sql('problems.position'),
                    Arel.sql('problems.name'), Arel.sql('users.name'), Arel.sql('submissions.lang'),
                    Arel.sql('submissions.judge_worker'), Arel.sql('submissions.judge_attempts'),
                    Arel.sql('submissions.created_at'))
             .map do |id, slug, position, problem_name, user_name, lang, worker, attempts, created_at|
               {
                 id: id, contest_slug: slug, problem_position: position, problem_name: problem_name,
                 user_name: user_name, lang: lang, judge_worker: worker, judge_attempts: attempts,
                 created_at: iso(created_at)
               }
             end
    end
  end
end
