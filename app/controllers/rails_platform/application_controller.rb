module RailsPlatform
  # Inherits the host's controller (config.parent_controller), so the
  # engine's pages render in the host's layout, with its helpers and brand.
  class ApplicationController < RailsPlatform.config.parent_controller.constantize
    include RailsPlatform::Authentication unless ancestors.include?(RailsPlatform::Authentication)
    include RailsPlatform::VerifiesCaptcha
    helper RailsPlatform::CaptchaHelper

    # The host may already open every page (`allow_unauthenticated_access`
    # in its ApplicationController); skipping again must not raise.
    allow_unauthenticated_access raise: false
    RailsPlatform.config.skip_callbacks.each { |callback| skip_before_action callback, raise: false }

    # Rate-limit options for the engine's per-account limits: the configured
    # store, when there is one (a class name is looked up here, once the
    # app's code can load).
    def self.rate_limit_store_options
      store = RailsPlatform.rate_limit_store
      store ? { store: } : {}
    end

    helper_method :invite_only?, :registration_open?, :passkeys_enabled?

    private
      def invite_only? = RailsPlatform.invite_only?
      def registration_open? = RailsPlatform.registration_open?
      def passkeys_enabled? = RailsPlatform.config.passkeys

      # "Don't ask again" on the passkey offer, per browser.
      PASSKEY_OFFER_DECLINED_COOKIE = :rails_platform_passkey_offer_declined

      def passkey_offer_declined? = cookies.signed[PASSKEY_OFFER_DECLINED_COOKIE].present?

      def registration_closed_url
        closed = RailsPlatform.config.registration_closed_url
        closed ? instance_exec(&closed) : new_session_url
      end
  end
end
