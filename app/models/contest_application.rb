# コンテスト開催の申請。承認は ContestApplicationApprover が行う。
class ContestApplication < ApplicationRecord
  MAX_PENDING_PER_USER = 3
  MAX_ADMINS = 10
  SLUG_FORMAT = /\A[a-z0-9][a-z0-9_-]{2,39}\z/

  belongs_to :user
  belongs_to :reviewer, class_name: 'User', optional: true
  belongs_to :contest, optional: true
  has_many :contest_application_admins
  has_many :admin_users, through: :contest_application_admins, source: :user

  enum :status, { pending: 'pending', approved: 'approved', rejected: 'rejected' }
  enum :kind, { normal: 'normal', private: 'private' }, prefix: :kind, validate: true
  enum :standings_mode, { atcoder: 1, icpc: 2 }, validate: true

  validates :name, presence: true, length: { maximum: 100 }
  validates :slug, presence: true, format: { with: SLUG_FORMAT }, exclusion: { in: Contest::RESERVED_SLUGS }
  validates :description, length: { maximum: 4096 }
  validates :message, length: { maximum: 2000 }
  validates :penalty_time, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :start_at, :end_at, presence: true
  validate :end_at_after_start_at
  validate :start_at_in_future, on: :create
  validate :slug_available, if: :pending?
  validate :pending_limit, on: :create

  private

  def end_at_after_start_at
    return if start_at.blank? || end_at.blank?

    errors.add(:end_at, :invalid) unless end_at > start_at
  end

  def start_at_in_future
    errors.add(:start_at, :invalid) if start_at.present? && start_at <= Time.current
  end

  def slug_available
    return if slug.blank?

    errors.add(:slug, :taken) if Contest.exists?(slug: slug)
    others = ContestApplication.pending.where(slug: slug)
    others = others.where.not(id: id) if persisted?
    errors.add(:slug, :taken) if others.exists?
  end

  def pending_limit
    return if user.nil?

    errors.add(:base, "審査中の申請は #{MAX_PENDING_PER_USER} 件までです") if
      ContestApplication.pending.where(user_id: user_id).count >= MAX_PENDING_PER_USER
  end
end
