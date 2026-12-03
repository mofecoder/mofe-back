# 提出のソース。提出どうしの比較に使う
class V4::SubmissionsController < V4::ApplicationController
  # 閲覧の条件は提出の詳細 (Api::SubmissionsController#show) と同じ
  def source
    submission = Submission.includes(problem: :contest).find(params[:id])
    if submission.problem&.contest.nil?
      skip_authorization
      return render_404
    end

    authorize submission, :show?, policy_class: Api::SubmissionPolicy

    render json: SubmissionSourceBlueprint.render(submission)
  rescue Google::Cloud::NotFoundError
    render_api_error('ソースが見つかりません', status: :not_found)
  end
end
