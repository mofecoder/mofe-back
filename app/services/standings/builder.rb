# frozen_string_literal: true

# 順位表の集計。ユーザーに依存しない部分だけを計算する (ユーザーごとの加工は Api::StandingsController)。
#
# 戻り値 (キャッシュできるよう、ハッシュ・配列・数値・文字列・時刻・Symbol だけで作る):
#   {
#     problems: [{ id:, name:, slug:, position:, solved:, tried:, first_accept: }],
#     standings: [{ user:, result: { score:, time:, penalty: }, problems: [...], rank: }]
#   }
# problems の name は常に本物の名前で、出してよいかどうかは呼び出し側が決める。
#
# view: :frozen では、凍結の開始 (Contest#freeze_at) より後の提出を結果に入れず、
# 問題ごとの提出の数だけを frozen_count として返す。正誤や得点は漏らさない。
module Standings
  class Builder
    # @param contest [Contest]
    # @param exclude_open [Boolean] オープン参加を除く
    # @param team_only [Boolean] チーム参加だけにする
    # @param view [Symbol] :full / :frozen
    def initialize(contest, exclude_open: false, team_only: false, view: :full)
      @contest = contest
      @cutoff = view == :frozen ? contest.freeze_at : nil
      @frozen_counts = Hash.new(0)
      @exclude_open = exclude_open
      @team_only = team_only
      @penalty_time = contest.penalty_time
      @started_at = contest.start_at
    end

    def call
      problems = load_problems
      regs, team_table, user_to_reg = load_registrations
      problem_score_table = problems.transform_values { |p| p.testcase_sets.to_a.sum(&:points) }
      problem_writers = problems.transform_values do |p|
        Set.new(p.tester_relations.map(&:tester_user_id) + [p.writer_user_id])
      end

      first_ac = group_submissions(problems, regs, user_to_reg, problem_writers)

      res, solved, trying =
        if @contest.icpc?
          icpc_standings(regs, team_table, problems, problem_score_table)
        else
          atcoder_standings(regs, team_table, problems, problem_score_table)
        end

      problem_res = problems.map do |id, task|
        fa = first_ac[id]
        user = fa[1] ? team_table[fa[1]] : nil
        {
          id: id,
          name: task.name,
          slug: task.slug,
          position: task.position,
          solved: solved[id],
          tried: solved[id] + trying[id],
          first_accept: user ? {
            time: (fa[0] - @started_at).to_i,
            user: user.slice(:name, :atcoder_id, :atcoder_rating)
          } : nil
        }
      end

      add_frozen_counts(res, regs.keys, problems.keys)
      { problems: problem_res, standings: rank(res) }
    end

    private

    # @return [Hash{Integer => Problem}] 出題順
    def load_problems
      Problem.where(contest_id: @contest.id)
             .preload(:testcase_sets, :tester_relations)
             .order(Arel.sql('LENGTH(position)'))
             .order(:position)
             .index_by(&:id)
    end

    # @return [Array] [regs, team_table, user_to_reg]
    def load_registrations
      banned = @contest.standings_bans.pluck(:user_id).to_set
      regs = {}
      team_table = {}
      user_to_reg = {}

      reg = @contest.registrations.includes(:user)
      team_reg = @contest.team_registrations.includes(team_registration_users: :user)

      if @exclude_open
        reg = reg.where(open_registration: false)
        team_reg = team_reg.where(open_registration: false)
      end
      reg = [] if @team_only

      reg.each do |registration|
        next if banned.include?(registration.user_id)

        regs[registration.id] = []
        team_table[registration.id] = registration.user.slice(:name, :atcoder_id, :atcoder_rating).symbolize_keys
        team_table[registration.id][:team_member] = nil
        team_table[registration.id][:open] = registration.open_registration
        user_to_reg[registration.user.id] = registration.id
      end
      team_reg.each do |registration|
        members = registration.team_registration_users.reject { |member| banned.include?(member.user_id) }
        next if members.empty?

        regs[-registration.id] = []
        team_table[-registration.id] = {
          name: registration.name,
          atcoder_id: nil,
          atcoder_rating: -1,
          team_member: members.map { |member| member.user.name },
          open: registration.open_registration
        }
        members.each do |reg_u|
          user_to_reg[reg_u.user_id] = -registration.id
        end
      end

      [regs, team_table, user_to_reg]
    end

    # 提出を参加登録ごとにまとめる (regs に足す)。問題ごとの最初の AC も返す
    # @return [Hash{Integer => Array}] problem_id => [AC した時刻, 参加登録の id]
    def group_submissions(problems, regs, user_to_reg, problem_writers)
      admins = Set.new(@contest.contest_admins.pluck(:user_id) + User.where(role: 'admin').pluck(:id))
      first_ac = problems.keys.index_with { [nil, nil] }

      submissions = Submission.where(problem_id: problems.keys)
                              .where(created_at: @started_at..@contest.end_at)
                              .where(output_capture: nil) # デバッグ提出は順位に入れない
                              .select('user_id, problem_id, status, point, judge_token, submissions.created_at')
                              .order(created_at: :asc)

      submissions.each do |sub|
        next if problem_writers[sub.problem_id].include?(sub.user_id)
        next if admins.include?(sub.user_id)

        reg_id = user_to_reg[sub.user_id]
        next unless regs[reg_id]

        if @cutoff && sub.created_at >= @cutoff
          @frozen_counts[[reg_id, sub.problem_id]] += 1
          next
        end

        regs[reg_id] << sub
        if sub.status == 'AC' && first_ac[sub.problem_id][0].nil?
          first_ac[sub.problem_id] = [sub.created_at, reg_id]
        end
      end
      first_ac
    end

    def atcoder_standings(regs, team_table, problems, problem_score_table)
      res = []
      solved = problems.keys.index_with { 0 }
      trying = problems.keys.index_with { 0 }
      regs.each do |reg_id, value|
        ls = []
        group = value.group_by(&:problem_id)
        score_sum = 0
        time_max = 0
        penalty = 0
        problems.each do |id, problem|
          s = group[id]
          if s.nil?
            ls << {}
            next
          end
          tmp = aggregate(s)
          if tmp.nil?
            ls << {}
            next
          end
          tmp[:time] = (tmp[:time] - @started_at).to_i

          if tmp[:score] > 0
            penalty += tmp[:penalty]
            time_max = tmp[:time] if tmp[:time] > time_max
            score_sum += tmp[:score]

            tmp[:penalty] = nil if tmp[:penalty] == 0
            solved[id] += 1 if tmp[:score] == problem_score_table[problem.id]
          elsif tmp[:penalty] > 0
            tmp = { penalty: tmp[:penalty] }
            trying[id] += 1
          else
            tmp = { penalty: 0 }
          end

          ls << tmp
        end

        res << {
          user: team_table[reg_id],
          result: {
            score: score_sum,
            time: time_max + penalty * @penalty_time,
            penalty: penalty == 0 ? nil : penalty
          },
          problems: ls
        }
      end

      [res, solved, trying]
    end

    def icpc_standings(regs, team_table, problems, problem_score_table)
      res = []
      solved = problems.keys.index_with { 0 }
      trying = problems.keys.index_with { 0 }
      regs.each do |reg_id, value|
        ls = []
        group = value.group_by(&:problem_id)
        score_sum = 0
        time_sum = 0
        penalty = 0
        problems.each do |id, problem|
          s = group[id]
          if s.nil?
            ls << { is_in_progress: false }
            next
          end
          tmp = aggregate(s)
          is_in_progress = s.any? { |sub| judging?(sub) }
          if tmp.nil?
            ls << { is_in_progress: is_in_progress }
            next
          end
          tmp[:time] = (tmp[:time] - @started_at).to_i

          if tmp[:score] == problem_score_table[problem.id]
            penalty += tmp[:penalty]
            time_sum += tmp[:time]
            score_sum += 1

            tmp[:penalty] = nil if tmp[:penalty] == 0
            solved[id] += 1
          elsif tmp[:penalty] > 0
            tmp = { penalty: tmp[:penalty] }
            trying[id] += 1
          else
            tmp = { penalty: 0 }
          end

          tmp[:is_in_progress] = is_in_progress
          ls << tmp
        end

        res << {
          user: team_table[reg_id],
          result: {
            score: score_sum,
            time: time_sum + penalty * @penalty_time,
            penalty: penalty == 0 ? nil : penalty
          },
          problems: ls
        }
      end

      [res, solved, trying]
    end

    # res は reg_ids の順、各行の problems は problem_ids の順に並んでいる前提で、セルに frozen_count を足す。
    def add_frozen_counts(res, reg_ids, problem_ids)
      return if @frozen_counts.empty?

      res.zip(reg_ids).each do |row, reg_id|
        row[:problems] = row[:problems].zip(problem_ids).map do |cell, problem_id|
          count = @frozen_counts[[reg_id, problem_id]]
          count.positive? ? cell.merge(frozen_count: count) : cell
        end
      end
    end

    def rank(res)
      res.sort! do |a, b|
        if a[:result][:score] == b[:result][:score]
          a[:result][:time] <=> b[:result][:time]
        else
          b[:result][:score] <=> a[:result][:score]
        end
      end

      if res.length > 0
        res[0][:rank] = 1
        1.upto(res.length - 1) do |i|
          if res[i - 1][:result][:score] == res[i][:result][:score] &&
              res[i - 1][:result][:time] == res[i][:result][:time]
            res[i][:rank] = res[i - 1][:rank]
          else
            res[i][:rank] = i + 1
          end
        end
      end
      res
    end

    # @param [Array<Submission>] submissions 時刻の昇順
    # @return [Hash, nil]
    def aggregate(submissions)
      confirmed_pena = 0
      now_pena = 0
      max_point = -1
      time = nil

      submissions.each do |sub|
        next if judging?(sub)
        next if %w[IE CE].include?(sub.status)

        score = sub.point || 0
        if score > max_point
          max_point = score
          confirmed_pena = now_pena
          time = sub.created_at
        end
        now_pena += 1 if %w[WA RE OLE MLE TLE QLE].include?(sub.status)
      end

      confirmed_pena = now_pena if max_point == 0

      max_point == -1 ? nil : { score: max_point, time: time, penalty: confirmed_pena }
    end

    # ジャッジ中かどうか。go-judge の worker はジャッジの途中で暫定結果 (WA など) を status に書くので、
    # ジャッジトークンがあれば status にかかわらずジャッジ中とみなす
    # @param [Submission] sub
    def judging?(sub)
      sub.judge_token.present? || %w[WJ WR CP WIP].include?(sub.status)
    end
  end
end
