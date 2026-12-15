module RailsPlatform
  # The WebAuthn relying party is the host serving this request (localhost
  # in development, the public host in production). Browsers bind passkeys
  # to it and refuse them outside secure contexts (HTTPS/localhost).
  #
  # config.webauthn_rp_id widens it to a parent domain for the hosts under
  # it, so one passkey works across subdomains. Passkeys are bound to the RP
  # ID they were created with: changing it means adding them again.
  module WebAuthnRelyingParty
    extend ActiveSupport::Concern

    included do
      before_action :require_passkeys_enabled
    end

    private
      def relying_party
        @relying_party ||= WebAuthn::RelyingParty.new(
          allowed_origins: [ request.base_url ], id: relying_party_id,
          name: RailsPlatform.config.app_name || Rails.application.class.module_parent_name
        )
      end

      def relying_party_id
        domain = RailsPlatform.config.webauthn_rp_id
        host = request.host.to_s.downcase
        domain.present? && (host == domain || host.end_with?(".#{domain}")) ? domain : request.host
      end

      # The browser's PublicKeyCredential JSON, handed to webauthn-ruby for
      # verification only (never assigned to a model).
      def webauthn_params = params.require(:credential).to_unsafe_h

      def require_passkeys_enabled
        head :not_found unless RailsPlatform.config.passkeys
      end

      def render_passkey_failure
        render json: { error: t("rails_platform.passkeys.failed") }, status: :unprocessable_content
      end
  end
end
