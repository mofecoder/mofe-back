class V4::StandingsBansController < V4::ApplicationController
  before_action :authorize_contest
  rescue_from ActiveRecord::RecordNotFound, with: :render_404

  def index
    bans = @contest.standings_bans.includes(:user).order(id: :desc)
    team_names = @contest.team_registrations.joins(:team_registration_users)
                         .where(team_registration_users: { user_id: bans.map(&:user_id) })
                         .pluck('team_registration_users.user_id', :name).to_h
    render json: StandingsBanBlueprint.render_as_hash(bans, team_names: team_names)
  end

  def create
    name = params.permit(:user_name)[:user_name]
    return render_404 unless name.is_a?(String) && name.present?

    user = User.find_by!(name: name)
    ban = @contest.standings_bans.new(user: user, created_by: current_user)
    return render_validation_error(ban) unless ban.save

    head :created
  rescue ActiveRecord::RecordNotUnique
    render_api_error('すでに順位表から BAN されています。', status: :unprocessable_content)
  end

  def destroy
    @contest.standings_bans.find(params[:id]).destroy!
    head :no_content
  end

  private

  def authorize_contest
    @contest = Contest.find_by!(slug: params[:contest_slug])
    authorize @contest, policy_class: StandingsBanPolicy
  end
end
