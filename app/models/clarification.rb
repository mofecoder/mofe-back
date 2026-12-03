class Clarification < ApplicationRecord
  belongs_to :contest
  belongs_to :problem, optional: true
  belongs_to :user

  validates :question, presence: true, length: { maximum: Limits::MAX_QUESTION_CHARS }
  validates :answer, length: { maximum: Limits::MAX_ANSWER_CHARS }
end
