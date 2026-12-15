module RailsPlatform
  module Sessions
    # Sign in with a passkey: discoverable credentials, so no email is typed.
    # It replaces the password, so the authenticator must have verified its
    # user (biometrics or a PIN); holding the device is not enough.
    class PasskeysController < ApplicationController
      include WebAuthnRelyingParty

      rate_limit to: 20, within: 3.minutes, only: :create,
        with: -> { render json: { error: t("rails_platform.sessions.create.rate_limited") }, status: :too_many_requests }

      def options
        options = relying_party.options_for_authentication(user_verification: "required")
        session[:passkey_authentication_challenge] = options.challenge
        render json: options
      end

      def create
        passkey = RailsPlatform::Passkey.find_by(external_id: webauthn_params["id"].to_s)
        challenge = session.delete(:passkey_authentication_challenge)
        return render_passkey_failure unless passkey && challenge

        credential = verified_credential do
          relying_party.verify_authentication(webauthn_params, challenge,
            public_key: passkey.public_key, sign_count: passkey.sign_count, user_verification: true)
        end
        return render_passkey_failure unless credential

        passkey.update!(sign_count: credential.sign_count, last_used_at: Time.current)
        start_new_session_for passkey.user
        RailsPlatform.instrument(:sign_in, user: passkey.user, method: "passkey")
        flash[:notice] = t("rails_platform.sessions.create.signed_in")
        render json: { redirect_url: after_authentication_url }
      end
    end
  end
end
