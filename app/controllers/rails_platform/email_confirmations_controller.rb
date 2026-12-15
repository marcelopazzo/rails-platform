module RailsPlatform
  # The link sign-up emails: a page, since mail scanners open links on their
  # own, where the account's password confirms the address and signs in.
  # Asking for the password means only whoever set it can confirm it. The
  # browser that set the password skips that step (EmailConfirmationBrowser).
  class EmailConfirmationsController < ApplicationController
    include EmailConfirmationBrowser

    before_action :set_user
    # Password guesses, per account like sign-in.
    rate_limit to: 10, within: 15.minutes, only: :update, name: "account",
      by: -> { @user&.id || request.remote_ip },
      with: -> { redirect_to email_confirmation_path(token: params[:token]), alert: t("rails_platform.sessions.create.rate_limited") },
      **rate_limit_store_options

    def show
      sign_in_confirmed if confirm { email_confirmation_remembered?(@user) }
    end

    def update
      return wrong_password unless confirm { @user.authenticate(params[:password].to_s) }

      sign_in_confirmed
    end

    private
      # Under the row's lock, so a sign-up replacing the password can't
      # interleave; the proof is checked inside it.
      def confirm
        @user.with_lock do
          next false if @user.email_confirmed? || !yield

          @user.confirm_email!
          true
        end
      end

      def sign_in_confirmed
        forget_email_confirmation
        start_new_session_for @user
        RailsPlatform.instrument(:sign_up, user: @user, method: "password")
        redirect_to after_authentication_url, notice: t("rails_platform.registrations.create.welcome")
      end

      def set_user
        @user = RailsPlatform.user_class.find_by_token_for(:email_confirmation, params[:token].to_s)
        redirect_to new_session_path, alert: t("rails_platform.email_confirmations.invalid") unless @user
      end

      def wrong_password
        flash.now[:alert] = t("rails_platform.email_confirmations.update.wrong_password")
        render :show, status: :unprocessable_content
      end
  end
end
