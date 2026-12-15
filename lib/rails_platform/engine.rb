module RailsPlatform
  class Engine < ::Rails::Engine
    # Without isolate_namespace the name would be "rails_platform_engine";
    # tailwindcss-rails looks for app/assets/tailwind/<engine_name>/engine.css.
    engine_name "rails_platform"

    # Not isolated on purpose: the engine's controllers inherit the host's
    # ApplicationController and render in its layout, and its routes are
    # drawn into the host's route set (`rails_platform_routes`), so the
    # layout's own route helpers keep working on the engine's pages.
    initializer "rails_platform.routes" do
      ActionDispatch::Routing::Mapper.include(RailsPlatform::Routes)
    end

    # Kept out of the logs whatever the host filters itself: passwords,
    # tokens (the `token` path parameter of reset, invitation and
    # confirmation links) and Turnstile's one-time token, posted as
    # `cf-turnstile-response`.
    initializer "rails_platform.filter_parameters" do |app|
      app.config.filter_parameters += [ :passw, :token, :turnstile ]
    end

    # The same tokens where they sit in the path: the "Started GET" line
    # and logged redirects (FilterTokenPaths).
    initializer "rails_platform.filter_token_paths" do |app|
      ActionDispatch::Request.prepend(RailsPlatform::FilterTokenPaths)
      app.config.filter_redirect << RailsPlatform::FilterTokenPaths::TOKEN_PATH
    end

    # The posthog-js relay, outside any locale scope. A neutral path: ad
    # block lists catch /posthog, /analytics and /tracking. Not drawn when
    # analytics is off for good, or when the host draws it itself.
    initializer "rails_platform.analytics_routes" do |app|
      app.routes.prepend do
        config = RailsPlatform.config
        rails_platform_analytics_relay if config.analytics != false && config.analytics_relay_route
      end
    end

    # Error tracking: unhandled exceptions in requests, jobs and runners,
    # plus everything reported to Rails.error. Exceptions a controller
    # rescues are expected outcomes and stay out. The Active Job
    # instrumentation stays off: Solid Queue runs jobs inside the Rails
    # executor, which already reports a failed job to Rails.error, so it
    # would capture the same exception twice. Users are known only by their
    # analytics_id. Nothing is sent until Analytics.start! runs PostHog.init.
    # Left alone when analytics is off for good, so a host with its own
    # posthog-rails setup keeps it.
    initializer "rails_platform.posthog" do
      next if RailsPlatform.config.analytics == false

      PostHog::Rails.configure do |config|
        config.auto_capture_exceptions = true
        config.report_rescued_exceptions = false
        config.auto_instrument_active_job = false
        config.capture_user_context = true
        config.current_user_resolver = proc { RailsPlatform.config.analytics_current_user&.call }
        config.user_id_method = :analytics_id
        config.use_tracing_headers = false
      end
    end

    # The captcha widget and the analytics <body> data, in every view.
    initializer "rails_platform.helpers" do
      ActiveSupport.on_load(:action_controller_base) do
        helper RailsPlatform::CaptchaHelper, RailsPlatform::AnalyticsHelper
      end
    end

    config.after_initialize do
      RailsPlatform::Analytics.start!
      RailsPlatform::Analytics::AuthEvents.subscribe
    end

    # The Stimulus controllers and posthog-js, for hosts on importmap + propshaft.
    initializer "rails_platform.assets" do |app|
      if app.config.respond_to?(:assets)
        app.config.assets.paths << root.join("app/javascript")
        app.config.assets.paths << root.join("vendor/javascript")
      end
    end

    initializer "rails_platform.importmap", before: "importmap" do |app|
      app.config.importmap.paths << root.join("config/importmap.rb") if app.config.respond_to?(:importmap)
    end
  end
end
