module RailsPlatform
  module CaptchaHelper
    # The Turnstile widget for a form (nil while the captcha is off). The
    # Stimulus controller loads Cloudflare's script with the page's CSP
    # nonce and renders the widget explicitly, so Turbo visits work too.
    # `hold_submit: false` lets the form submit without a token, for forms
    # where the server needs one only sometimes.
    def rails_platform_captcha_widget(hold_submit: true)
      return unless RailsPlatform::Captcha.enabled?

      tag.div data: {
        controller: "rails-platform--captcha",
        rails_platform__captcha_site_key_value: RailsPlatform::Captcha.site_key,
        rails_platform__captcha_language_value: I18n.locale.to_s.downcase,
        rails_platform__captcha_theme_value: RailsPlatform.config.turnstile_theme,
        rails_platform__captcha_nonce_value: content_security_policy_nonce,
        rails_platform__captcha_hold_submit_value: hold_submit
      } do
        tag.div(data: { rails_platform__captcha_target: "widget" }) +
          tag.p(t("rails_platform.captcha.waiting"), hidden: true, class: "mt-1 text-sm opacity-70", role: "status",
            data: { rails_platform__captcha_target: "hint" })
      end
    end
  end
end
