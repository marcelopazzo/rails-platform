module RailsPlatform
  # The captcha check for a form: Turnstile's token (`cf-turnstile-response`)
  # when the captcha is on, or the host's own config.captcha_verifier. Hosts
  # can include it in their own controllers for other public forms (a
  # waitlist, a contact form), with `rails_platform_captcha_widget` in the
  # view.
  module VerifiesCaptcha
    extend ActiveSupport::Concern

    private
      def captcha_valid?
        verifier = RailsPlatform.config.captcha_verifier
        return instance_exec(&verifier) if verifier

        RailsPlatform::Captcha.client.verify(params["cf-turnstile-response"])
      end
  end
end
