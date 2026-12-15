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

    # The passkey and captcha Stimulus controllers, for hosts on importmap + propshaft.
    initializer "rails_platform.assets" do |app|
      app.config.assets.paths << root.join("app/javascript") if app.config.respond_to?(:assets)
    end

    initializer "rails_platform.importmap", before: "importmap" do |app|
      app.config.importmap.paths << root.join("config/importmap.rb") if app.config.respond_to?(:importmap)
    end
  end
end
