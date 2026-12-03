class Api::ApplicationController < ApplicationController
  include Pundit::Authorization
  after_action :verify_authorized

  rescue_from Pundit::NotAuthorizedError, with: :render_403

  private

  # キーがあり、値が false / 0 以外なら true (値なしの指定も true)
  def flag_param?(key)
    return false unless params.key?(key)

    !%w[false 0].include?(params[key].to_s.downcase)
  end
end
