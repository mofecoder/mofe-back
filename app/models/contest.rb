class Contest < ApplicationRecord
  # フロントの /manage/contests/〇〇 の固定のページと重なる slug
  RESERVED_SLUGS = %w[new applications].freeze

  has_many :problems, -> { order('char_length(`position`)').order(:position) }, dependent: :restrict_with_error
  has_many :clarifications, dependent: :destroy
  has_many :standings_bans, dependent: :destroy
  has_many :registrations, dependent: :destroy
  has_many :team_registrations, dependent: :destroy
  has_many :contest_admins, dependent: :destroy
  enum :standings_mode, { atcoder: 1, icpc: 2 }, default: :atcoder

  validates :slug, presence: true, uniqueness: true, exclusion: { in: RESERVED_SLUGS }
  validates :start_at, :end_at, presence: true
  validate :end_at_after_start_at
  validates :freeze_minutes, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
  validate :freeze_within_contest

  def to_param
    slug
  end

  # @param [User] user
  def registered?(user)
    user.present? && (user.contest_admin?(id) || participant?(user))
  end

  # 管理権限によるみなし登録を含めず、実際の参加登録だけを調べる。
  def participant?(user)
    registrations.exists?(user_id: user.id) ||
      team_registrations.joins(:team_registration_users).exists?(team_registration_users: { user_id: user.id })
  end

  # ユーザが登録済みのチーム登録（未所属なら nil）
  # @param [User, nil] user
  def team_registration_of(user)
    return nil if user.nil?

    team_registrations.eager_load(:team_registration_users)
                      .find_by(team_registration_users: { user_id: user.id })
  end

  # 自分を含むチームメンバーの user_id（チーム未所属なら []）
  # @param [User, nil] user
  def teammate_user_ids(user)
    team = team_registration_of(user)
    return [] if team.nil?

    # team_registration_of の eager_load は自分の行だけに絞られるため、メンバーは別途取得する
    TeamRegistrationUser.where(team_registration_id: team.id).pluck(:user_id)
  end

  def admin?(user)
    user.present? && (user.admin? || contest_admins.exists?(user: user))
  end

  def writer_or_tester?(user)
    return false if user.nil?
    return true if admin?(user)

    self.problems.exists?(writer_user_id: user.id) ||
      TesterRelation.exists?(problem: self.problems, tester_user_id: user.id, approved: true)
  end

  def ended?
    end_at.past?
  end

  def freeze_enabled?
    freeze_minutes.to_i.positive?
  end

  # @return [Time, nil] 凍結が始まる時刻。凍結しないなら nil
  def freeze_at
    freeze_enabled? ? end_at - freeze_minutes.minutes : nil
  end

  # 凍結の開始から unfreeze_at まで（unfreeze_at が nil なら手動で解除するまで）が凍結中。
  # @param at [Time]
  def frozen?(at = Time.current)
    return false unless freeze_enabled?

    at >= freeze_at && (unfreeze_at.nil? || at < unfreeze_at)
  end

  # 終了後の結果（他の人の提出）を公開してよいか。終了していて、凍結が解除されていること。
  # 解説はこの判定を使わず、凍結に関係なく終了後に公開する。
  def results_public?
    ended? && !frozen?
  end

  private

  def end_at_after_start_at
    return if start_at.blank? || end_at.blank?

    errors.add(:end_at, :invalid) unless end_at > start_at
  end

  def freeze_within_contest
    return if freeze_minutes.nil? || start_at.blank? || end_at.blank?

    errors.add(:freeze_minutes, :invalid) if freeze_minutes.minutes > end_at - start_at
  end
end
