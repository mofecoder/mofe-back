# frozen_string_literal: true

class ContestApplicationPolicy < ApplicationPolicy
  def initialize(user, record)
    raise Pundit::NotAuthorizedError unless user
    super
  end

  def index?
    true
  end

  def create?
    true
  end

  def show?
    user.admin? || owner? || record.admin_users.exists?(user.id)
  end

  # 取り下げ
  def destroy?
    owner? && record.pending?
  end

  def approve?
    user.admin? && record.pending?
  end

  def reject?
    approve?
  end

  private

  def owner?
    record.user_id == user.id
  end

  class Scope < ApplicationPolicy::Scope
    # 管理者は全部、それ以外は自分の申請と、共同管理者に指名された申請
    def resolve
      return scope.all if user.admin?

      scope.where(user_id: user.id).or(scope.where(id: ContestApplicationAdmin.where(user_id: user.id).select(:contest_application_id)))
    end
  end
end
