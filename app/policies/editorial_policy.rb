# frozen_string_literal: true

# 解説の公開。record は Contest。
class EditorialPolicy < ApplicationPolicy
  def index?
    record.results_public? || record.admin?(user)
  end
end
