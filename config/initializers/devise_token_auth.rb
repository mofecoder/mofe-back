# frozen_string_literal: true

DeviseTokenAuth.setup do |config|
  # API-only 構成のためセッションミドルウェアを持たない。
  # true だと set_user_by_token が devise の bypass_sign_in を使い
  # warden 経由でセッションに書き込むため DisabledSessionError になる。
  # false にすると sign_in(..., store: false, bypass: false) に切り替わる。
  config.bypass_sign_in = false

  # By default the authorization headers will change after each request. The
  # client is responsible for keeping track of the changing tokens. Change
  # this to false to prevent the Authorization header from changing after
  # each request.
  config.change_headers_on_each_request = false

  # By default, users will need to re-authenticate after 2 weeks. This setting
  # determines how long tokens will remain valid after they are issued.
  config.token_lifespan = 4.weeks

  # Limiting the token_cost to just 4 in testing will increase the performance of
  # your test suite dramatically. The possible cost value is within range from 4
  # to 31. It is recommended to not use a value more than 10 in other environments.
  config.token_cost = Rails.env.test? ? 4 : 10

  # Sets the max number of concurrent devices per user, which is 10 by default.
  # After this limit is reached, the oldest tokens will be removed.
  # config.max_number_of_devices = 10

  # Sometimes it's necessary to make several requests to the API at the same
  # time. In this case, each request in the batch will need to share the same
  # auth token. This setting determines how far apart the requests can be while
  # still using the same auth token.
  # config.batch_request_buffer_throttle = 5.seconds

  # This route will be the prefix for all oauth2 redirect callbacks. For
  # example, using the default '/omniauth', the github oauth2 provider will
  # redirect successful authentications to '/omniauth/github/callback'
  # config.omniauth_prefix = "/omniauth"

  # アカウント更新 (PUT /api/auth) では、メールアドレスもパスワードも現在のパスワードを必須にする。
  # トークンが漏れても、アカウントを乗っ取られないようにするため。
  config.check_current_password_before_update = :attributes

  # メールアドレスの変更を、新しいアドレスの確認が済むまで保留する (confirmable の reconfirmable)。
  config.send_confirmation_email = true
  # 確認のリンクを開いた後の行き先。リンクの redirect_url は書き換えられるので、許可リストにあるものだけ使う
  frontend_url = Rails.configuration.x.frontend_url
  config.default_confirm_success_url = "#{frontend_url}/auth/confirmed"
  config.redirect_whitelist = ["#{frontend_url}/**"]

  # By default we will use callbacks for single omniauth.
  # It depends on fields like email, provider and uid.
  # config.default_callbacks = true

  # Makes it possible to change the headers names
  # config.headers_names = {:'access-token' => 'access-token',
  #                        :'client' => 'client',
  #                        :'expiry' => 'expiry',
  #                        :'uid' => 'uid',
  #                        :'token-type' => 'token-type' }

  # By default, only Bearer Token authentication is implemented out of the box.
  # If, however, you wish to integrate with legacy Devise authentication, you can
  # do so by enabling this flag. NOTE: This feature is highly experimental!
  # config.enable_standard_devise_support = false
end
