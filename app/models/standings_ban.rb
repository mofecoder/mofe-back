class StandingsBan < ApplicationRecord
  belongs_to :contest
  belongs_to :user
  belongs_to :created_by, class_name: 'User'

  validate :registered_participant

  private

  def registered_participant
    return unless contest && user
    return if contest.participant?(user)

    errors.add(:base, 'このコンテストに参加登録していません。')
  end
end
