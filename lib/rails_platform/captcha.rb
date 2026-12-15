require "net/http"

module RailsPlatform
  # Bot check on the public account forms (Cloudflare Turnstile). On when
  # config.captcha is true (or a lambda returning true, e.g. an admin pause)
  # and both keys are set; otherwise every request passes, so development,
  # tests and a deploy without keys run as before. `client` is the swap
  # point for tests.
  module Captcha
    mattr_writer :client

    class << self
      def client
        return Null.new unless enabled?

        @@client ||= Turnstile.new(secret_key: RailsPlatform.config.turnstile_secret_key)
      end

      def enabled?
        configured? && switched_on?
      end

      def configured?
        RailsPlatform.config.turnstile_site_key.present? && RailsPlatform.config.turnstile_secret_key.present?
      end

      def site_key = RailsPlatform.config.turnstile_site_key

      # For the host's Content-Security-Policy (script-src and frame-src):
      # whenever the keys are set, paused or not, so a page opened during a
      # pause still loads the widget once it resumes.
      def browser_origins = configured? ? [ Turnstile::ORIGIN ] : []

      private
        def switched_on?
          flag = RailsPlatform.config.captcha
          flag.respond_to?(:call) ? flag.call : flag
        end
    end

    # Passes everything: the captcha is off.
    class Null
      def verify(_token) = true
    end
  end
end
