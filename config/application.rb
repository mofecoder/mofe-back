require_relative "boot"

require "rails/all"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module CafecoderBackRails
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.time_zone = "Central Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")

    # Only loads a smaller set of middleware suitable for API only apps.
    # Middleware like session, flash, cookies can be added back manually.
    # Skip views, helpers and assets when generating a new resource.
    config.api_only = true

    config.i18n.default_locale = :ja

    # メールのリンクの行き先。本番は production.rb で上書きする
    config.x.frontend_url = ENV.fetch('MOFE_FRONTEND_URL', 'http://localhost:8000')
    config.x.api_url = ENV.fetch('MOFE_API_URL', 'http://localhost:3000')
    config.x.problem_memory_limit_editable = ENV['MOFE_PROBLEM_MEMORY_LIMIT_EDITABLE'] == 'true'
    config.time_zone = 'Tokyo'

    # 標準のルート (/rails/active_storage/*) は使わない。
    # direct_uploads は認証なしで blob を作れてしまうため、アップロードは V4::UploadsController を通す。
    config.active_storage.draw_routes = false
    # 画像の解析 (サイズの取得など) は使わないので止める
    config.active_storage.analyzers = []
  end
end
