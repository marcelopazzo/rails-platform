module RailsPlatform
  class PasswordsMailer < ApplicationMailer
    def reset(user, locale = I18n.default_locale.to_s)
      @user = user
      I18n.with_locale(locale) do
        @url = edit_password_url(token: user.password_reset_token, locale: url_locale)
        mail subject: t(".subject"), to: user.email_address
      end
    end
  end
end
