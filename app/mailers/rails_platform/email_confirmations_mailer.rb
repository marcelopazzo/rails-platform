module RailsPlatform
  # Sign-up's mailbox check, and the note sent instead when the address
  # already has an account (sign-up answers the same either way). The token
  # is made here, at delivery, since job arguments are logged.
  class EmailConfirmationsMailer < ApplicationMailer
    def confirm(user, locale = I18n.default_locale.to_s)
      @user = user
      I18n.with_locale(locale) do
        @url = email_confirmation_url(token: user.generate_token_for(:email_confirmation), locale: url_locale)
        mail subject: t(".subject"), to: user.email_address
      end
    end

    def already_registered(user, locale = I18n.default_locale.to_s)
      @user = user
      I18n.with_locale(locale) do
        @sign_in_url = new_session_url(locale: url_locale)
        @reset_url = new_password_url(locale: url_locale)
        mail subject: t(".subject"), to: user.email_address
      end
    end
  end
end
