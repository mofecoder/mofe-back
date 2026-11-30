# frozen_string_literal: true

class CodeTestPolicy < ApplicationPolicy
  def initialize(user, record)
    raise Pundit::NotAuthorizedError unless user
    super
  end

  # ログインしていれば誰でも（言語とコンテストはコントローラで確かめる）
  def create?
    true
  end

  # ログインしていれば誰でも（本人の行だけに Scope で絞る）
  def latest?
    true
  end

  # 本人のものだけ
  def show?
    record.is_a?(CodeTest) && record.user_id == user.id
  end

  class Scope < ApplicationPolicy::Scope
    def resolve
      scope.where(user: user)
    end
  end
end
