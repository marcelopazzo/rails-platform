module RailsPlatform
  # Password reset by email. Invited accounts can also set their first
  # password here.
  class PasswordsController < ApplicationController
    before_action :set_user_by_token, only: %i[edit update]
    rate_limit to: 10, within: 3.minutes, only: :create,
      with: -> { redirect_to new_password_path, alert: t("rails_platform.passwords.create.rate_limited") }
    # Per recipient as well, so nobody floods an inbox with reset emails.
    # Past the limit the answer is the usual one, with no email: it tells
    # nothing about the account.
    rate_limit to: 3, within: 1.hour, only: :create, name: "recipient",
      by: -> { RailsPlatform.user_class.throttle_key(submitted_email_address) || request.remote_ip },
      with: -> { redirect_to new_session_path, notice: t("rails_platform.passwords.create.sent") },
      **rate_limit_store_options

    def new
    end

    def create
      unless captcha_valid?
        return redirect_to new_password_path(email_address: submitted_email_address), alert: t("rails_platform.captcha.failed")
      end

      if (user = RailsPlatform.user_class.find_by(email_address: submitted_email_address))
        PasswordsMailer.reset(user, I18n.locale.to_s).deliver_later
      end
      redirect_to new_session_path, notice: t(".sent")
    end

    def edit
    end

    # The reset link reached the mailbox: that confirms the address too, in
    # the same update and under the row's lock, so a sign-up can't slip its
    # password in between. has_secure_password ignores a blank password and
    # `permit` drops one that isn't a string (`password[]=`): either would
    # "succeed" without changing anything.
    def update
      attributes = params.permit(:password, :password_confirmation)
        .merge(email_confirmed_at: @user.email_confirmed_at || Time.current)
      if attributes[:password].present? && @user.with_lock { @user.update(attributes) }
        # A reset is the way back into a compromised account: anything an
        # intruder could have added to sign in again goes too.
        @user.sessions.destroy_all
        removed_passkeys = @user.passkeys.destroy_all.any?
        RailsPlatform.instrument(:password_reset, user: @user)
        redirect_to new_session_path, notice: removed_passkeys ? t(".passkeys_removed") : t(".updated")
      else
        @user.errors.add(:password, :blank) if attributes[:password].blank?
        redirect_to edit_password_path(token: params[:token]), alert: @user.errors.full_messages.to_sentence
      end
    end

    private
      def set_user_by_token
        @user = RailsPlatform.user_class.find_by_password_reset_token!(params[:token])
      rescue ActiveSupport::MessageVerifier::InvalidSignature, ActiveRecord::RecordNotFound
        redirect_to new_password_path, alert: t("rails_platform.passwords.invalid_token")
      end
  end
end
