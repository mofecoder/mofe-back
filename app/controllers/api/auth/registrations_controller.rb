# サインアップ (POST /api/auth) とアカウント更新 (PUT /api/auth) にレート制限を掛けるため
# devise_token_auth のコントローラを継承している
# コンテストの参加登録 (Api::RegistrationsController) とは別物
class Api::Auth::RegistrationsController < DeviseTokenAuth::RegistrationsController
  include Api::Auth::RateLimited

  # アカウントの大量作成を防ぐ (IP 単位)
  rate_limit to: 5, within: 1.hour, only: :create, name: 'create', with: :render_auth_rate_limited
  # 現在のパスワードの総当たりを防ぐ (IP 単位)
  rate_limit to: 10, within: 10.minutes, only: :update, name: 'update', with: :render_auth_rate_limited

  protected

  def resource_data
    super(resource_json: @resource.token_validation_response)
  end

  # 新規登録は確認メールなしで使えるようにする
  def build_resource
    super
    @resource.skip_confirmation!
  end
end
