class Clarification < ApplicationRecord
  belongs_to :contest
  belongs_to :problem, optional: true
  belongs_to :user

  # お知らせは、コンテストの管理者が全員に向けて出す質問の一種。本文は question に入れる。
  enum :kind, { question: 'question', announcement: 'announcement' }, prefix: :kind

  validates :question, presence: true
  validates :question, length: { maximum: Limits::MAX_QUESTION_CHARS }, if: :kind_question?
  validates :question, length: { maximum: Limits::MAX_ANNOUNCEMENT_CHARS }, if: :kind_announcement?
  validates :answer, length: { maximum: Limits::MAX_ANSWER_CHARS }
end
