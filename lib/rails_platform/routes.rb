module RailsPlatform
  # `rails_platform_routes` in the host's config/routes.rb draws the account
  # routes into the host's own route set, so their helpers (new_session_path,
  # passkeys_path...) read like the host's own. Draw it inside a locale scope
  # when the app has one. Routes for features switched off answer 404.
  module Routes
    def rails_platform_routes
      scope module: "rails_platform" do
        resource :session, only: %i[new create destroy]
        # "Sign out everywhere else", from the host's account page.
        delete "session/others" => "sessions#destroy_others", as: :other_sessions
        post "session/passkey/options" => "sessions/passkeys#options", as: :session_passkey_options
        post "session/passkey" => "sessions/passkeys#create", as: :session_passkey

        resource :registration, only: %i[new create]
        resources :passwords, param: :token, only: %i[new create edit update]
        resources :email_confirmations, param: :token, only: %i[show update]
        resources :invitations, param: :token, only: :show do
          post :accept, on: :member
        end
        resources :passkeys, only: %i[create destroy] do
          post :options, on: :collection
        end
      end
    end
  end
end
