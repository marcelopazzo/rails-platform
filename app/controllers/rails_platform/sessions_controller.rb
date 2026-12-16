module RailsPlatform
  class SessionsController < ApplicationController
    include EmailConfirmationBrowser

    rate_limit to: 10, within: 3.minutes, only: :create,
      with: -> { redirect_to new_session_path, alert: t("rails_platform.sessions.create.rate_limited") }
    # Per account as well, whatever the address: guesses at one password
    # spread over many addresses stop here. Passkey sign-in is not affected.
    rate_limit to: 10, within: 15.minutes, only: :create, name: "account",
      by: -> { RailsPlatform.user_class.throttle_key(submitted_email_address) || request.remote_ip },
      with: -> { redirect_to new_session_path, alert: t("rails_platform.sessions.create.rate_limited") },
      **rate_limit_store_options

    before_action :require_authentication, only: :destroy_others

    def new
      redirect_to after_authentication_url if authenticated?
    end

    def create
      unless captcha_valid?
        return redirect_to new_session_path(email_address: submitted_email_address), alert: t("rails_platform.captcha.failed")
      end

      user = RailsPlatform.user_class.authenticate_by(email_address: submitted_email_address.to_s, password: params[:password].to_s)
      return redirect_to new_session_path(email_address: submitted_email_address), alert: t(".invalid") unless user

      if RailsPlatform.config.email_confirmation && !user.email_confirmed?
        user.send_email_confirmation!
        remember_email_confirmation(user)
        return redirect_to new_session_path(email_address: submitted_email_address), alert: t(".confirm_email")
      end

      start_new_session_for user
      RailsPlatform.instrument(:sign_in, user:, method: "password")
      return offer_passkey if offer_passkey?(user)

      redirect_to after_authentication_url, notice: t(".signed_in")
    end

    def destroy
      if authenticated?
        user = current_user
        terminate_session
        RailsPlatform.instrument(:sign_out, user:)
      end
      redirect_to after_sign_out_url, status: :see_other, notice: t(".signed_out")
    end

    # Signs the account out of every other browser and device (a lost phone,
    # a shared computer), keeping this session.
    def destroy_others
      others = current_user.sessions.where.not(id: RailsPlatform::Current.session.id)
      ended = others.active.count
      others.destroy_all
      redirect_back_or_to root_path, status: :see_other, notice: t(".ended", count: ended)
    end

    private
      # Only where this host also serves the passkey pages: an app may draw
      # sign-in alone on a second host.
      def offer_passkey?(user)
        passkeys_enabled? && RailsPlatform.config.passkey_offer && respond_to?(:offer_passkeys_path, true) &&
          !passkey_offer_declined? && user.passkeys.none? &&
          served_here?(offer_passkeys_path) && served_here?(options_passkeys_path, method: "POST")
      end

      # Where the sign-in was going waits in the session while the offer
      # shows (never the offer itself, which a signed-out visit remembers,
      # under whatever prefix, such as a locale, it was visited with).
      def offer_passkey
        destination = after_authentication_url
        session[:after_passkey_offer] = destination unless offer_page?(destination)
        redirect_to offer_passkeys_path, notice: t(".signed_in")
      end

      def offer_page?(url)
        route = recognize(URI.parse(url.to_s).path.to_s)
        route.present? && route[:controller] == "rails_platform/passkeys" && route[:action] == "offer"
      rescue URI::InvalidURIError
        false
      end

      def served_here?(path, method: "GET") = recognize(path, method:).present?

      # Paths are as the app links them, with any script name (an app
      # served under a sub-path) in front: the router matches without it.
      def recognize(path, method: "GET")
        path = path.delete_prefix(request.script_name) if request.script_name.present? && path.start_with?("#{request.script_name}/")
        env = request.env.merge("PATH_INFO" => path, "REQUEST_METHOD" => method)
        Rails.application.routes.recognize_path_with_request(ActionDispatch::Request.new(env), path, {}, raise_on_missing: false)
      rescue ActionController::RoutingError
        nil
      end
  end
end
