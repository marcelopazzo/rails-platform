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
      # verification only (never assigned to a model). Anything that isn't
      # an object counts as an empty one, and fails verification.
      def webauthn_params
        credential = params[:credential]
        credential.is_a?(ActionController::Parameters) ? credential.to_unsafe_h : {}
      end

      # The verified credential, or nil when it doesn't verify. These
      # endpoints take JSON from anyone: besides its own errors,
      # webauthn-ruby raises whatever decoding garbage raises (a missing
      # field, bad base64, client data that isn't JSON, a bare RuntimeError
      # for a wrong type or id), and all of it is the same refusal. Only
      # the class is logged, so a bug here doesn't hide behind the refusal.
      def verified_credential
        yield
      rescue WebAuthn::Error
        nil
      rescue StandardError => e
        Rails.logger.info("[passkeys] credential refused: #{e.class}")
        nil
      end

      def require_passkeys_enabled
        head :not_found unless RailsPlatform.config.passkeys
      end

      def render_passkey_failure
        render json: { error: t("rails_platform.passkeys.failed") }, status: :unprocessable_content
      end
  end
end
