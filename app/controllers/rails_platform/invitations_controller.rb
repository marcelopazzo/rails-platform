module RailsPlatform
  # Signing up through an invitation link: open even while the site is
  # invite-only, with any email address. An email invitation fills in its
  # address, which can still be changed.
  class InvitationsController < ApplicationController
    include EmailConfirmationBrowser

    before_action :require_invitations_enabled
    before_action :set_invitation
    rate_limit to: 5, within: 10.minutes, only: :accept,
      with: -> { redirect_to invitation_path(token: params[:token]), alert: t("rails_platform.invitations.rate_limited") }

    def show
      return redirect_to after_authentication_url, notice: t(".signed_in") if authenticated?

      @user = RailsPlatform.user_class.new(email_address: @invitation.email)
    end

    def accept
      @user = @invitation.redeem(params.expect(user: %i[email_address password password_confirmation]))
      return refuse unless @user

      if @user.persisted? && (@user.email_confirmed? || !RailsPlatform.config.email_confirmation)
        start_new_session_for @user
        RailsPlatform.instrument(:sign_up, user: @user, method: "invitation")
        redirect_to after_sign_up_url, notice: t(".welcome")
      elsif @user.persisted?
        @user.send_email_confirmation!
        remember_email_confirmation(@user)
        redirect_to new_session_path, notice: t("rails_platform.registrations.create.check_email")
      else
        render :show, status: :unprocessable_content
      end
    end

    private
      def require_invitations_enabled
        head :not_found unless RailsPlatform.config.invitations
      end

      def set_invitation
        @invitation = RailsPlatform::Invitation.find_by(token: params[:token].to_s)
        refuse unless @invitation&.usable?
      end

      # While sign-up is closed, where closed sign-up goes (e.g. a
      # waitlist), with rails_platform.invitations.unusable_closed when the
      # app has that text (e.g. "join the waitlist"); on an open site, to
      # sign-in.
      def refuse
        if registration_open?
          redirect_to new_session_path, alert: t("rails_platform.invitations.unusable")
        else
          redirect_to registration_closed_url,
            alert: t("rails_platform.invitations.unusable_closed", default: :"rails_platform.invitations.unusable")
        end
      end
  end
end
