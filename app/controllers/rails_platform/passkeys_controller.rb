module RailsPlatform
  # The signed-in user's passkeys, managed from the host's account page
  # (the rails_platform/passkeys/manage partial). A passkey signs in on its
  # own, so it must verify its user (biometrics or a PIN): one that only
  # proves it was touched is refused here and at sign-in.
  class PasskeysController < ApplicationController
    include WebAuthnRelyingParty

    before_action :require_authentication

    def options
      user = current_user
      options = relying_party.options_for_registration(
        user: { id: user.webauthn_id, name: user.email_address, display_name: user.email_address },
        exclude: user.passkeys.pluck(:external_id),
        authenticator_selection: { resident_key: "required", user_verification: "required" }
      )
      session[:passkey_registration_challenge] = options.challenge
      render json: options
    end

    def create
      challenge = session.delete(:passkey_registration_challenge)
      return render_passkey_failure unless challenge

      credential = verified_credential { relying_party.verify_registration(webauthn_params, challenge, user_verification: true) }
      return render_passkey_failure unless credential

      current_user.passkeys.create!(external_id: credential.id, public_key: credential.public_key,
        sign_count: credential.sign_count, name: passkey_name)
      flash[:notice] = t(".added")
      render json: { redirect_url: from_offer? ? after_passkey_offer_url : return_url }
    rescue ActiveRecord::RecordInvalid
      render_passkey_failure
    end

    # The page a password sign-in stops at to offer a passkey (see
    # config.passkey_offer). Done or not wanted, it moves on.
    def offer
      return redirect_to after_passkey_offer_url if current_user.passkeys.any? || passkey_offer_declined?

      @continue_url = session[:after_passkey_offer] || root_url
    end

    # "Don't ask again on this browser."
    def decline_offer
      cookies.permanent.signed[PASSKEY_OFFER_DECLINED_COOKIE] = { value: "1", httponly: true, same_site: :lax, secure: request.ssl? }
      redirect_to after_passkey_offer_url, status: :see_other
    end

    def destroy
      current_user.passkeys.find(params[:id]).destroy!
      redirect_back_or_to root_path, notice: t(".removed"), status: :see_other
    end

    private
      def passkey_name = params[:name].to_s.strip.presence&.truncate(60) || t("rails_platform.passkeys.create.default_name")

      def after_passkey_offer_url
        flash.keep
        session.delete(:after_passkey_offer) || root_url
      end

      def from_offer?
        referer = URI.parse(request.referer.to_s) rescue nil
        referer.is_a?(URI::HTTP) && referer.host == request.host && referer.path == offer_passkeys_path
      end

      # Back to the page that added it, on this site only: the referer's
      # path on this origin, never its scheme or host (the browser follows
      # this URL, and "javascript://<host>/..." also parses with a host).
      def return_url
        referer = URI.parse(request.referer.to_s) rescue nil
        return root_url unless referer.is_a?(URI::HTTP) && referer.host == request.host

        "#{request.base_url}#{referer.request_uri}"
      end
  end
end
