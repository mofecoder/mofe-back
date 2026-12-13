class StandingsBanPolicy < ApplicationPolicy
  def index?
    record.admin?(user)
  end

  alias create? index?
  alias destroy? index?
end
