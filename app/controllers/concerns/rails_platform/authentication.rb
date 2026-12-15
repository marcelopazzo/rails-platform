module RailsPlatform
  # Include in the host's ApplicationController. Every action then requires
  # a signed-in account unless the controller calls
  # `allow_unauthenticated_access`. `current_user` and `authenticated?` are
  # available in controllers and views.
  module Authentication
    extend ActiveSupport::Concern

    RETURN_PATH_MAX_BYTES = 2_000

    included do
      before_action :require_authentication
      helper_method :authenticated?, :current_user
    end

    class_methods do
      def allow_unauthenticated_access(**options)
        skip_before_action :require_authentication, **options
      end
    end

    private
      def authenticated?
        resume_session.present?
      end

      def current_user
        resume_session&.user
      end

      def require_authentication
        resume_session || request_authentication
      end

      def resume_session
        RailsPlatform::Current.session ||= find_session_by_cookie
      end

      # Expired sessions no longer sign in; each use pushes the idle
      # timeout forward.
      def find_session_by_cookie
        RailsPlatform::Session.from_cookies(cookies)
      end

      def request_authentication
        session[:return_to_after_authenticating] = request.fullpath if returnable_request?
        redirect_to new_session_path
      end

      # Only a page the browser navigated to is worth coming back to: not a
      # form post, a fetch, a Turbo Frame, a prefetch, or a URL too long for
      # the session cookie.
      def returnable_request?
        request.get? && !request.xhr? && request.format.html? &&
          request.headers["Turbo-Frame"].blank? &&
          request.headers["X-Sec-Purpose"].blank? && request.headers["Sec-Purpose"].blank? &&
          request.fullpath.bytesize <= RETURN_PATH_MAX_BYTES
      end

      def after_authentication_url
        session.delete(:return_to_after_authenticating) ||
          (instance_exec(&RailsPlatform.config.after_sign_in_url) if RailsPlatform.config.after_sign_in_url) ||
          root_url
      end

      # A new account goes to config.after_sign_up_url (e.g. onboarding)
      # when the app sets one, else wherever a sign-in would.
      def after_sign_up_url
        return after_authentication_url unless RailsPlatform.config.after_sign_up_url

        session.delete(:return_to_after_authenticating)
        instance_exec(&RailsPlatform.config.after_sign_up_url)
      end

      def after_sign_out_url
        (instance_exec(&RailsPlatform.config.after_sign_out_url) if RailsPlatform.config.after_sign_out_url) ||
          new_session_path
      end

      # The cookie is Secure whenever the request came over HTTPS, without
      # counting on the host's force_ssl to flag it (plain HTTP in
      # development still works).
      def start_new_session_for(user)
        user.sessions.create!(user_agent: request.user_agent, ip_address: request.remote_ip).tap do |session|
          RailsPlatform::Current.session = session
          cookies.signed[RailsPlatform.config.session_cookie] = {
            value: session.id, httponly: true, same_site: :lax, secure: request.ssl?,
            expires: RailsPlatform.config.session_max_age
          }
        end
      end

      def terminate_session
        RailsPlatform::Current.session&.destroy
        cookies.delete(RailsPlatform.config.session_cookie)
        # The cookie lasts long, so clear what this browser kept rather than
        # leave it to the next person on a shared computer.
        reset_session
      end

      # The email typed into a form: a string or nothing. An array
      # (`email_address[]=`) would match any of its addresses in a lookup
      # while counting as a different key in the per-account limits.
      def submitted_email_address
        params[:email_address].then { |value| value if value.is_a?(String) }
      end
  end
end
