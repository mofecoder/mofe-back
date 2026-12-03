# コンテストの問題ごとの解説
class V4::EditorialsController < V4::ApplicationController
  def index
    contest = Contest.find_by!(slug: params[:contest_slug])
    authorize contest, policy_class: EditorialPolicy

    problems = contest.problems.where.not(editorial: [nil, ''])
    render json: {
      editorial_url: contest.editorial_url,
      editorials: EditorialBlueprint.render_as_hash(problems)
    }
  end
end
