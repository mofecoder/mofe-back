class Api::Manage::ContestsController < Api::ApplicationController
  before_action :authenticate_user!

  def index
    authorize [:api, Contest], :manage_index?

    admin = current_user.admin?
    contests = admin ? Contest.all : current_user.involved_contests
    administered_ids = current_user.administered_contests.ids.to_set unless admin
    rows = contests.order(id: :desc).map do |contest|
      contest.as_json(only: [:slug, :name, :kind, :start_at, :end_at])
             .merge(can_edit: admin || administered_ids.include?(contest.id))
    end
    render json: rows
  end

  def show
    # @type [Contest]
    contest = Contest.preload(problems: [:writer_user, :testcase_sets]).find_by!(slug: params[:slug])
    authorize [:api, contest], :manage_show?

    render json: contest, serializer: Manage::ContestSerializer, show_editorial: true
  end
end
