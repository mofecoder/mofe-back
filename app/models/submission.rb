class Submission < ApplicationRecord
  belongs_to :problem
  belongs_to :user
  has_many :testcase_results_raw, class_name: 'TestcaseResult'
  has_many :testcase_results, -> { joins(:testcase).order(:name) }, dependent: :delete_all
  has_many :testcase_results_in_contest,
           -> { order(:status) },
           class_name: 'TestcaseResult'

  # ジャッジ待ち・ジャッジ中の status
  JUDGING_STATUSES = %w[WJ WR CP WIP].freeze
  NO_TESTCASE_STATUSES = %w[CE IE].freeze

  scope :user_id, -> (user_id) { where(user_id: user_id) }

  def public?
    public
  end

  # TLE ノックアウトでジャッジを終えたか（残りのテストケースを飛ばしたので結果の件数が足りない）
  def tle_knockout_finished?
    tle_knockout && judge_token.nil? && !JUDGING_STATUSES.include?(status) && !NO_TESTCASE_STATUSES.include?(status)
  end

  class << self
    def search_by_user_id(user_id)
      user_id(user_id)
    end
  end
end
