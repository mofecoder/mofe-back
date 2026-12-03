class Api::StandingsController < Api::ApplicationController
  def index
    # @type [Contest]
    contest = Contest.find_by!(slug: params[:contest_slug])
    authorize [:api, contest], :standings?
    show_problems = policy([:api, contest]).show_problems?

    # frozen_view は、凍結されていない順位表を見られる人が凍結表示を確認するための指定
    frozen = contest.frozen? &&
             (!policy([:api, contest]).see_unfrozen_standings? || flag_param?(:frozen_view))
    data = Standings::Cache.fetch(
      contest, exclude_open: flag_param?(:exclude_open), team_only: flag_param?(:team_only),
               view: frozen ? :frozen : :full
    )

    problem_res = show_problems ? present_problems(contest, data[:problems]) : []
    res = data[:standings]
    res = res.map { |row| row.merge(problems: []) } unless show_problems
    res = sort_by_column(res, problem_res)

    render json: { problems: problem_res, standings: res, frozen: frozen }
  end

  private

  # クエリのフラグを判定する
  # キーがあり、値が false / 0 以外なら true (値なしの ?exclude_open も true)
  def flag_param?(key)
    return false unless params.key?(key)

    !%w[false 0].include?(params[key].to_s.downcase)
  end

  # 問題の一覧に、見てよい問題の名前を入れる
  # @param problems [Array<Hash>] Standings::Builder の problems
  def present_problems(contest, problems)
    visible = problem_name_visible(contest)
    problems.map do |problem|
      problem.except(:id).merge(name: visible.call(problem[:id]) ? problem[:name] : nil)
    end
  end

  # 問題の名前を見せてよいかを返す関数。Problem#has_permission? と同じ条件を、
  # コンテスト単位の判定は 1 回だけ、問題単位の判定はメモリ上で行う (問題ごとにクエリを投げない)
  # @return [Proc] problem_id => Boolean
  def problem_name_visible(contest)
    user = current_user
    all = contest.end_at.past? ||
          (contest.start_at.past? && contest.registered?(user)) ||
          (user.present? && (user.contest_admin?(contest.id) ||
            (contest.writer_or_tester?(user) && (contest.official_mode || contest.start_at.past?))))
    return ->(_id) { true } if all
    return ->(_id) { false } if user.nil?

    # 出題者・承認済みのテスターの問題だけ見られる
    problems = Problem.where(contest_id: contest.id).preload(:tester_relations)
    ids = problems.select do |problem|
      problem.writer_user_id == user.id ||
        problem.tester_relations.any? { |t| t.tester_user_id == user.id && t.approved }
    end.map(&:id).to_set
    ->(id) { ids.include?(id) }
  end

  # sort_column の問題の得点順に並べ替える。指定がなければそのまま
  def sort_by_column(res, problem_res)
    column = params[:sort_column]
    return res unless column.is_a?(String)

    index = problem_res.index { |problem| problem[:position] == column.upcase }
    return res if index.nil?

    multiply = params[:order] == 'asc' ? 1 : -1
    res.sort_by.with_index do |x, i|
      [
        (x[:problems][index][:score] || 0) * multiply,
        (x[:problems][index][:time] || 0) * multiply * -1,
        i + 1
      ]
    end
  end
end
