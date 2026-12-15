module RailsPlatform
  # The browser that set an unconfirmed account's password (sign-up, an
  # invitation, a sign-in refused for confirming) remembers it in its
  # session, so the confirmation link opened there confirms without asking
  # for the password again. The proof is bound to that password: a newer
  # sign-up for the address spends it. Another browser or device still asks.
  #
  # The session cookie is encrypted, but its size shows. Sign-up answers the
  # same for every address, so it always writes a value of the same length:
  # the proof, or random filler when there is nothing to remember (a
  # confirmed account, no account).
  module EmailConfirmationBrowser
    extend ActiveSupport::Concern

    SESSION_KEY = :email_confirmation

    private
      def remember_email_confirmation(user)
        pending = user && !user.email_confirmed?
        session[SESSION_KEY] = pending ? user.email_confirmation_browser_proof : SecureRandom.hex(32)
      end

      def email_confirmation_remembered?(user)
        proof = session[SESSION_KEY]
        proof.is_a?(String) && ActiveSupport::SecurityUtils.secure_compare(proof, user.email_confirmation_browser_proof)
      end

      def forget_email_confirmation
        session.delete(SESSION_KEY)
      end
  end
end
