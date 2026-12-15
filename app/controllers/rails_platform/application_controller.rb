module RailsPlatform
  # Inherits the host's controller (config.parent_controller), so the
  # engine's pages render in the host's layout, with its helpers and brand.
  class ApplicationController < RailsPlatform.config.parent_controller.constantize
    include RailsPlatform::Authentication unless ancestors.include?(RailsPlatform::Authentication)
    include RailsPlatform::VerifiesCaptcha
    helper RailsPlatform::CaptchaHelper

    allow_unauthenticated_access
    RailsPlatform.config.skip_callbacks.each { |callback| skip_before_action callback, raise: false }

    # Rate-limit options for the engine's per-account limits: the configured
    # store, when there is one.
    def self.rate_limit_store_options
      store = RailsPlatform.config.rate_limit_store
      store ? { store: } : {}
    end

    helper_method :invite_only?, :registration_open?, :passkeys_enabled?

    private
      def invite_only? = RailsPlatform.invite_only?
      def registration_open? = RailsPlatform.registration_open?
      def passkeys_enabled? = RailsPlatform.config.passkeys

      def registration_closed_url
        closed = RailsPlatform.config.registration_closed_url
        closed ? instance_exec(&closed) : new_session_url
      end
  end
end
