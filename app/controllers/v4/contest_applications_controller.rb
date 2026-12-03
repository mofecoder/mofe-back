# コンテスト開催の申請
class V4::ContestApplicationsController < V4::ApplicationController
  before_action :set_application, only: %i[show destroy approve reject]

  rate_limit to: 5, within: 1.hour, only: :create, name: 'create', with: :render_rate_limited

  def index
    authorize ContestApplication

    applications = policy_scope(ContestApplication).order(id: :desc)
    applications = applications.where(status: params[:status]) if ContestApplication.statuses.key?(params[:status])
    render json: ContestApplicationBlueprint.render(applications)
  end

  def show
    authorize @application
    render json: ContestApplicationBlueprint.render(@application, view: :detail)
  end

  def create
    authorize ContestApplication

    admin_names = Array(params.dig(:contest_application, :admin_names)).map { |name| name.to_s.strip }.reject(&:empty?).uniq
    admins, missing = resolve_admins(admin_names)
    if missing.any?
      render_api_error("存在しないユーザーがいます: #{missing.join(', ')}", status: :unprocessable_content)
      return
    end

    application = current_user.contest_applications.build(application_params)
    application.admin_users = admins
    if application.save
      ContestApplicationMailer.submitted(application).deliver_later
      render json: ContestApplicationBlueprint.render(application, view: :detail), status: :created
    else
      render_validation_error(application, status: :unprocessable_content)
    end
  end

  def destroy
    authorize @application

    @application.discard
    head :no_content
  end

  def approve
    authorize @application

    ContestApplicationApprover.new(@application, reviewer: current_user).approve!(comment: params[:comment])
    render json: ContestApplicationBlueprint.render(@application.reload, view: :detail)
  rescue ContestApplicationApprover::Error => e
    render_api_error(e.message, status: :conflict)
  rescue ActiveRecord::RecordInvalid => e
    render_validation_error(e.record, status: :unprocessable_content)
  end

  def reject
    authorize @application

    ContestApplicationApprover.new(@application, reviewer: current_user).reject!(comment: params[:comment])
    render json: ContestApplicationBlueprint.render(@application.reload, view: :detail)
  rescue ContestApplicationApprover::Error => e
    render_api_error(e.message, status: :conflict)
  end

  private

  def set_application
    @application = ContestApplication.find(params[:id])
  end

  def application_params
    params.require(:contest_application).permit(
      :name, :slug, :description, :kind, :standings_mode, :penalty_time, :start_at, :end_at, :message
    )
  end

  # @return [Array(Array<User>, Array<String>)] 指名されたユーザー（申請者自身は除く）と、見つからなかった名前
  def resolve_admins(names)
    users = User.resolve_names(names)
    missing = names.reject { |name| users.key?(name.downcase) }
    [users.values.reject { |user| user.id == current_user.id }, missing]
  end

  def render_rate_limited
    render_api_error('申請が多すぎます。しばらく待ってからやり直してください。', status: :too_many_requests)
  end
end
