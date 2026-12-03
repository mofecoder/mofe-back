# frozen_string_literal: true

# 解説の公開。record は Contest。順位表の凍結とは関係なく、終了後に公開する。
class EditorialPolicy < ApplicationPolicy
  def index?
    record.ended? || record.admin?(user)
  end
end
