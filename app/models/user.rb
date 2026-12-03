# frozen_string_literal: true

class User < ActiveRecord::Base
  has_many :submissions
  has_many :writer_problems, class_name: 'Problem', foreign_key: 'writer_user_id'
  has_many :tester_relations, foreign_key: :tester_user_id, dependent: :destroy
  has_many :contest_admins, dependent: :destroy
  has_many :administered_contests, through: :contest_admins, source: :contest
  has_many :tester_problems, through: :tester_relations, source: :problem
  has_many :clarifications
  has_many :registrations
  has_many :uploads
  has_many :contest_applications
  has_many :code_tests
  enum :role, { member: 'member', writer: 'writer', admin: 'admin' }

  def login=(login)
    @login = login
  end

  def login
    @login || self.name || self.email
  end

  # 名前 (大文字・小文字を区別しない) からユーザーを引く
  # @param names [Array<String>]
  # @return [Hash{String => User}] 小文字にした名前 → ユーザー
  def self.resolve_names(names)
    where(name: names).index_by { |user| user.name.downcase }
  end

  def contest_admin?(contest)
    return true if self.admin?

    if contest.is_a?(Integer)
      contest = Contest.find(contest)
    end

    contest.present? && contest.admin?(self)
  end

  def writer?
    self.role == 'writer'
  end

  def involved_contests
    tested_problems = tester_problems.where(tester_relations: { approved: true })
    Contest.where(id: administered_contests.select(:id))
           .or(Contest.where(id: writer_problems.select(:contest_id)))
           .or(Contest.where(id: tested_problems.select(:contest_id)))
  end

  # Include default devise modules. Others available are:
  # :lockable, :timeoutable and :omniauthable
  # 新規登録は確認なしで使えるようにし (Api::Auth::RegistrationsController)、確認が要るのはメールアドレスの変更だけ。
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :trackable, :validatable, :confirmable,
          authentication_keys: [:email, :name]
  include DeviseTokenAuth::Concerns::User

  # 認証の応答に管理画面への導線の判定を足す
  def token_validation_response
    super.merge(
      'manages_contests' => admin? || involved_contests.exists?,
      'manages_problems' => admin? || writer? || administered_contests.exists? ||
                            tester_relations.where(approved: true).exists?
    )
  end

  # devise_token_auth が devise_will_save_change_to_email? を false にするので、validatable の一意性の確認は働かない
  validates :email, uniqueness: { case_sensitive: false }, allow_blank: true, if: :will_save_change_to_email?
  validates :name, presence: true, uniqueness: { case_sensitive: false }, length: { in: 3..20 }
  validates_format_of :name, with: /\A[a-zA-Z0-9_]{3,20}\z/, multiline: false
end
