# メールアドレス変更の確認 (GET /api/auth/confirmation) と確認メールの再送 (POST)。
class Api::Auth::ConfirmationsController < DeviseTokenAuth::ConfirmationsController
  include Api::Auth::RateLimited

  rate_limit to: 5, within: 1.hour, only: :create, name: 'create', with: :render_auth_rate_limited

  private

  # フロントは別のホストなので、リダイレクトを許可する。行き先は redirect_url で許可リストに限っている
  def redirect_options
    { allow_other_host: true }
  end

  # リンクの redirect_url は書き換えられるので、許可リストにあるときだけ使う (オープンリダイレクトの対策)
  def redirect_url
    url = params[:redirect_url]
    return DeviseTokenAuth.default_confirm_success_url if url.blank? || blacklisted_redirect_url?(url)

    url
  end
end
