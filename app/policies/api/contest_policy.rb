# frozen_string_literal: true

# コンテストそのものに加え、コンテストに紐づくリソース（registrations /
# contest_admins / tasks / standings / manage/contests）の認可もここに集約する。
# 表示内容の決定に使う述語（include_tasks? など）も同居させている。
class Api::ContestPolicy < Api::ApplicationPolicy
  def index?
    true
  end

  def show?
    true
  end

  def create?
    admin?
  end

  def update?
    contest_admin?
  end

  def set_task?
    contest_admin?
  end

  def rejudge?
    record.writer_or_tester?(user)
  end

  # tasks#remove_from_contest
  def remove_task?
    contest_admin?
  end

  # tasks#move
  def move_task?
    contest_admin?
  end

  # tasks#index
  def tasks_index?
    admin?
  end

  # submissions#index
  def submissions?
    signed_in?
  end

  # submissions#team
  def team_submissions?
    signed_in? && record.team_registration_of(user).present?
  end

  # submissions#all
  def all_submissions?
    visible_submission_problem_ids.any?
  end

  def standings?
    true
  end

  # clarifications#create: お知らせを投稿してよいか
  def create_announcement?
    contest_admin?
  end

  def register?
    signed_in?
  end

  def register_team?
    signed_in?
  end

  def unregister?
    signed_in?
  end

  # contest_admins#create / #destroy
  def manage_admins?
    admin?
  end

  # manage/contests#index: 管理または問題の作成・テストを担当するコンテストの一覧
  def manage_index?
    signed_in?
  end

  # manage/contests#show
  def manage_show?
    contest_admin?
  end

  # コンテスト管理者（サイト管理者を含む）か
  def contest_admin?
    record.admin?(user)
  end

  # --- 表示内容の決定に使う述語 ---

  # contests#show: 問題一覧を含めてよいか
  def include_tasks?
    record.end_at.past? ||
      (record.start_at.past? && record.registered?(user)) ||
      contest_admin?
  end

  # contests#show: 解説を出してよいか。順位表の凍結とは関係なく、終了後に公開する
  def show_editorial?
    record.ended? || contest_admin?
  end

  # standings#index: 凍結中でも、凍結されていない順位表を見てよいか
  def see_unfrozen_standings?
    signed_in? && record.writer_or_tester?(user)
  end

  # standings#index: 問題を出してよいか
  def show_problems?
    record.writer_or_tester?(user) || record.start_at.past?
  end

  # submissions#all: 提出を見せてよい問題の ID
  def visible_submission_problem_ids
    @visible_submission_problem_ids ||= build_visible_submission_problem_ids
  end

  # clarifications#index: シリアライザに渡す問題 ID
  def visible_clarification_problem_ids
    return [] unless signed_in?
    return record.problems.pluck(:id) + [nil] if contest_admin?

    writer_or_tester_problem_ids
  end

  # clarifications#index: 参照してよい clarification の絞り込み
  # @param relation [ActiveRecord::Relation]
  def visible_clarifications(relation)
    return relation.where(publish: true) unless signed_in?
    return relation if contest_admin?

    ids = writer_or_tester_problem_ids
    if ids.any?
      relation.where(publish: true)
              .or(relation.where(problem_id: ids))
              .or(relation.where(user_id: user.id))
    else
      relation.where(publish: true).or(relation.where(user_id: user.id))
    end
  end

  private

  def build_visible_submission_problem_ids
    return record.problems.pluck(:id) if record.results_public?
    return [] unless signed_in? && record.writer_or_tester?(user)
    return record.problems.pluck(:id) if record.official_mode || contest_admin?

    record.problems.includes(:tester_relations).filter_map do |problem|
      problem.id if problem.writer_user_id == user.id ||
        problem.tester_relations.exists?(tester_user_id: user.id, approved: true)
    end
  end

  def writer_or_tester_problem_ids
    @writer_or_tester_problem_ids ||=
      record.problems.where(writer_user_id: user.id).pluck(:id) +
      record.problems.joins(:testers).where('users.id': user.id).pluck(:id)
  end

  class Scope < Api::ApplicationPolicy::Scope
    def resolve
      return scope.all if admin?

      public_contests = scope.where.not(kind: 'private')
      return public_contests unless user

      public_contests.or(scope.where(id: user.involved_contests.select(:id)))
    end
  end
end
