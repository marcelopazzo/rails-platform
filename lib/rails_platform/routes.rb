module RailsPlatform
  # `rails_platform_routes` in the host's config/routes.rb draws the account
  # routes into the host's own route set, so their helpers (new_session_path,
  # passkeys_path...) read like the host's own. Draw it inside a locale scope
  # when the app has one. Routes for features switched off answer 404.
  #
  # `only:` / `except:` take route groups, so an app can draw some of them
  # under one constraint (e.g. sign-in on a second host) and the rest under
  # another. Every group the app's features use must be drawn somewhere.
  module Routes
    GROUPS = %i[sessions other_sessions registration passwords email_confirmations invitations passkeys].freeze

    def rails_platform_routes(only: GROUPS, except: [])
      groups = Array(only).map(&:to_sym) - Array(except).map(&:to_sym)
      unknown = groups + Array(except).map(&:to_sym) - GROUPS
      raise ArgumentError, "Unknown rails_platform route groups: #{unknown.join(", ")}" if unknown.any?

      scope module: "rails_platform" do
        if groups.include?(:sessions)
          resource :session, only: %i[new create destroy]
          post "session/passkey/options" => "sessions/passkeys#options", as: :session_passkey_options
          post "session/passkey" => "sessions/passkeys#create", as: :session_passkey
        end
        # "Sign out everywhere else", from the host's account page.
        delete "session/others" => "sessions#destroy_others", as: :other_sessions if groups.include?(:other_sessions)

        resource :registration, only: %i[new create] if groups.include?(:registration)
        resources :passwords, param: :token, only: %i[new create edit update] if groups.include?(:passwords)
        resources :email_confirmations, param: :token, only: %i[show update] if groups.include?(:email_confirmations)
        if groups.include?(:invitations)
          resources :invitations, param: :token, only: :show do
            post :accept, on: :member
          end
        end
        if groups.include?(:passkeys)
          resources :passkeys, only: %i[create destroy] do
            post :options, on: :collection
            get :offer, on: :collection
            post :decline_offer, on: :collection
          end
        end
      end
    end

    # The posthog-js relay at config.analytics_relay_path. The engine draws
    # it itself, outside any scope, unless config.analytics_relay_route is
    # false; then the host draws it where it wants (e.g. inside a host
    # constraint) with this.
    def rails_platform_analytics_relay
      match "#{RailsPlatform.config.analytics_relay_path.delete_prefix("/")}/*path" => "rails_platform/analytics_relay#forward",
        via: %i[get post], format: false, as: :rails_platform_analytics_relay
    end
  end
end
