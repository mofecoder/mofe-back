# frozen_string_literal: true

# 管理画面のダッシュボード（record は :dashboard）
class DashboardPolicy < ApplicationPolicy
  def initialize(user, record)
    raise Pundit::NotAuthorizedError unless user
    super
  end

  def show?
    user.admin?
  end
end
