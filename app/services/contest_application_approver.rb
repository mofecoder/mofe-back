# コンテスト開催の申請の承認と却下。
# 承認すると、コンテストを作り、申請者（と申請に書かれた共同管理者）をそのコンテストの管理者にする。
# 申請者が member なら writer にする（問題を作れるように）。
class ContestApplicationApprover
  class Error < StandardError; end

  # @param application [ContestApplication]
  # @param reviewer [User]
  def initialize(application, reviewer:)
    @application = application
    @reviewer = reviewer
  end

  # @return [Contest]
  # @raise [Error] 審査中でないとき
  # @raise [ActiveRecord::RecordInvalid] コンテストを作れないとき（slug が使われたなど）
  def approve!(comment: nil)
    contest = nil
    ApplicationRecord.transaction do
      ensure_pending!
      contest = create_contest!
      add_contest_admins!(contest)
      applicant.writer! if applicant.member?
      finish!(:approved, comment, contest: contest)
    end
    ContestApplicationMailer.approved(@application).deliver_later
    contest
  end

  # @raise [Error] 審査中でないとき
  def reject!(comment: nil)
    ApplicationRecord.transaction do
      ensure_pending!
      finish!(:rejected, comment)
    end
    ContestApplicationMailer.rejected(@application).deliver_later
  end

  private

  def applicant
    @application.user
  end

  def ensure_pending!
    @application.lock!
    raise Error, '審査中の申請ではありません' unless @application.pending?
  end

  def create_contest!
    Contest.create!(
      slug: @application.slug, name: @application.name, description: @application.description,
      kind: @application.kind, standings_mode: @application.standings_mode,
      penalty_time: @application.penalty_time, start_at: @application.start_at, end_at: @application.end_at
    )
  end

  def add_contest_admins!(contest)
    ([applicant] + @application.admin_users).uniq.each do |user|
      ContestAdmin.create!(contest: contest, user: user)
    end
  end

  def finish!(status, comment, contest: nil)
    @application.update!(
      status: status, contest: contest, reviewer: @reviewer, reviewed_at: Time.current, review_comment: comment
    )
  end
end
