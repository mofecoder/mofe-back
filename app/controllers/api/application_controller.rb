class Api::ApplicationController < ApplicationController
  include Pundit::Authorization
  after_action :verify_authorized

  rescue_from Pundit::NotAuthorizedError, with: :render_403
  rescue_from ProblemMemoryLimit::UnsupportedLegacySubmissions, with: :render_unsupported_legacy_submissions

  private

  def render_unsupported_legacy_submissions(error)
    render_api_error(error.message, status: :unprocessable_content, details: {
      execution_memory_limit: [ProblemMemoryLimit::LEGACY_ERROR],
      legacy_submission_count: [error.count.to_s]
    })
  end

  # キーがあり、値が false / 0 以外なら true (値なしの指定も true)
  def flag_param?(key)
    return false unless params.key?(key)

    !%w[false 0].include?(params[key].to_s.downcase)
  end
end
