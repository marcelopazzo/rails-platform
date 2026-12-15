module RailsPlatform
  # An email invitation (Invitation.email!): the link to sign up, in the
  # invitation's language.
  class InvitationsMailer < ApplicationMailer
    def invite(invitation)
      @invitation = invitation
      I18n.with_locale(invitation.locale) do
        @url = invitation_url(token: invitation.token, locale: url_locale)
        mail subject: t(".subject"), to: invitation.email
      end
    end
  end
end
