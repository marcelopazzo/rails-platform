module RailsPlatform
  # Sign-up with email and password. With email_confirmation on, a link sent
  # to the address confirms it before the account signs in, and the page
  # answers the same whether or not the address has an account, so it never
  # reveals which do. Closed while registration is off or the site is
  # invite-only (accounts then come from invitations).
  class RegistrationsController < ApplicationController
    include EmailConfirmationBrowser

    before_action :refuse_while_closed
    rate_limit to: 5, within: 10.minutes, only: :create,
      with: -> { redirect_to new_registration_path, alert: t("rails_platform.registrations.create.rate_limited") }

    def new
      return redirect_to after_authentication_url if authenticated?

      @user = RailsPlatform.user_class.new
    end

    def create
      attributes = params.expect(user: %i[email_address password password_confirmation])
      unless captcha_valid?
        @user = RailsPlatform.user_class.new(email_address: attributes[:email_address])
        flash.now[:alert] = t("rails_platform.captcha.failed")
        return render :new, status: :unprocessable_content
      end

      RailsPlatform.config.email_confirmation ? create_unconfirmed(attributes) : create_and_sign_in(attributes)
    end

    private
      # The form is checked the same way whether or not the address has an
      # account (only "already taken" is left out), so errors reveal nothing.
      def create_unconfirmed(attributes)
        @user = RailsPlatform.user_class.new(attributes)
        unless @user.valid? || @user.errors.all? { |error| error.attribute == :email_address && error.type == :taken }
          @user.errors.delete(:email_address, :taken)
          return render :new, status: :unprocessable_content
        end

        user = account_for(attributes)
        user&.send_email_confirmation!
        # Every time, account or not: see EmailConfirmationBrowser.
        remember_email_confirmation(user)
        redirect_to new_session_path, notice: t(".check_email")
      end

      # Without email confirmation the account signs in at once, so a taken
      # address is reported like any other error.
      def create_and_sign_in(attributes)
        @user = RailsPlatform.user_class.new(attributes)
        return render :new, status: :unprocessable_content unless @user.save

        start_new_session_for @user
        RailsPlatform.instrument(:sign_up, user: @user, method: "password")
        redirect_to after_authentication_url, notice: t(".welcome")
      end

      # The account for this address, created or (while unconfirmed) given
      # the newest password; a confirmed one keeps its password and its owner
      # gets a note. Confirming asks for the password, so claiming an address
      # first gains nothing. Nil when another sign-up created it meanwhile.
      def account_for(attributes)
        if (user = RailsPlatform.user_class.find_by(email_address: @user.email_address))
          user.with_lock { user.update!(attributes) unless user.email_confirmed? }
          user
        else
          @user.tap(&:save!)
        end
      rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
        nil
      end

      def refuse_while_closed
        redirect_to registration_closed_url, alert: t("rails_platform.registrations.closed") unless registration_open?
      end
  end
end
