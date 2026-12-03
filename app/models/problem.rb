class Problem < ApplicationRecord
  # 判定方式。interactive は提出と interactor をパイプでつないで判定する
  JUDGE_TYPES = %w[batch interactive].freeze

  belongs_to :contest, optional: true
  belongs_to :writer_user, class_name: 'User'
  has_many :testcases
  has_many :testcase_sets
  has_many :submissions
  has_many :tester_relations, dependent: :destroy
  has_many :testers, through: :tester_relations, source: :user
  has_many :clarifications

  validates :slug, uniqueness: true, allow_nil: true
  validates :submission_limit_1, presence: true, numericality: { only_integer: true, greater_than: 0 }
  validates :submission_limit_2, presence: true, numericality: { only_integer: true, greater_than: 0 }
  validates :judge_type, inclusion: { in: JUDGE_TYPES }
  validates :editorial, length: { maximum: Limits::MAX_EDITORIAL_CHARS }

  attribute :uuid, default: -> { SecureRandom.uuid }
  attribute :checker_path, default: 'checker_sources/wcmp.cpp'
  attribute :submission_limit_1, default: 5
  attribute :submission_limit_2, default: 60

  after_create :add_default_testcase_sets

  def samples
    set = testcase_sets.find_by(problem_id: id, is_sample: 1)
    return set unless set

    set.testcases
      .includes(:problem)
      .order(:name)
      .map do |m| {
          input: m.input_data(true),
          output: m.output_data(true),
          explanation: m.explanation
      }
    end
  end

  # @param [User] user
  def has_permission?(user)
    #@type [Contest]
    contest = self.contest
    return true if contest.end_at.past?
    return true if contest.start_at.past? && contest.registered?(user)
    user.present? && (
      user.contest_admin?(contest.id) ||
      writer_user_id == user.id ||
      tester_relations.exists?(tester_user_id: user.id, approved: true) ||
      (contest.writer_or_tester?(user) && (contest.official_mode || contest.start_at.past?))
    )
  end

  def check_admin_or_writer_or_tester(user)
    return false if user.blank?
    user.contest_admin?(contest.id) ||
        writer_user_id == user.id ||
        tester_relations.exists?(tester_user_id: user.id, approved: true) ||
        (contest.official_mode && contest.writer_or_tester?(user))
  end

  def tester?(user)
    tester_relations.exists?(tester_user_id: user.id, approved: true)
  end

  def to_param
    slug
  end

  # TLE ノックアウトが使えるか。NULL（デフォルト）なら、すべてのテストケースセットが all のとき使える
  # （worker の knockout::enabled と同じ判定）。削除済みのセットは default scope で除外される。
  # testcase_sets を preload 済みならそれを使う。
  def tle_knockout_enabled?
    return tle_knockout unless tle_knockout.nil?

    testcase_sets.all?(&:aggregate_type_all?)
  end

  def interactive?
    judge_type == 'interactive'
  end

  # interactor が設定されているか（worker と同じく、NULL と空文字は「無い」）
  def interactor?
    interactor_path.present?
  end

  private

  def add_default_testcase_sets
    self.testcase_sets.create(
      [
        { name: 'sample', points: 0, is_sample: true },
        { name: 'all', points: 100, is_sample: false }
      ]
    )
  end
end
