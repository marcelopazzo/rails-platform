module RailsPlatform
  # Include in the host's account model. It needs the columns added by the
  # engine's migrations: email_address, password_digest, webauthn_id,
  # email_confirmed_at, email_confirmation_sent_at and invitation_id.
  module Authenticatable
    extend ActiveSupport::Concern

    CONFIRMATION_RESEND_AFTER = 5.minutes
    CONFIRMATION_EMAILS_PER_DAY = 5

    included do
      has_secure_password

      # Sign-up proves the mailbox before the account signs in: the link
      # opens a page that also asks for the account's current password, so
      # whoever claimed an address first can't have its owner confirm their
      # password. The browser that set that password skips the question
      # (EmailConfirmationBrowser). The link is spent once confirmed.
      generates_token_for :email_confirmation, expires_in: 2.days do
        [ email_address, email_confirmed_at.to_i ]
      end

      has_many :sessions, class_name: "RailsPlatform::Session", foreign_key: :user_id,
        dependent: :destroy, inverse_of: :user
      has_many :passkeys, class_name: "RailsPlatform::Passkey", foreign_key: :user_id,
        dependent: :destroy, inverse_of: :user
      belongs_to :invitation, class_name: "RailsPlatform::Invitation", optional: true, inverse_of: :users

      normalizes :email_address, with: ->(email) { email.strip.downcase }

      validates :email_address, presence: true, uniqueness: true, format: { with: URI::MailTo::EMAIL_REGEXP }
      validates :password, length: { minimum: ->(_) { RailsPlatform.config.min_password_length } }, allow_nil: true

      before_create { self.webauthn_id ||= WebAuthn.generate_user_id }
    end

    class_methods do
      # Key for per-account rate limits (sign-in, password reset): the same
      # for every spelling of an address, and a digest, so no address sits
      # in the cache. Nil for a blank address.
      def throttle_key(email_address)
        normalized = normalize_value_for(:email_address, email_address.to_s)
        Digest::SHA256.hexdigest(normalized) if normalized.present?
      end
    end

    # The account's only identity in analytics (PostHog's distinct_id, in
    # the browser and on the server): an HMAC of the id under a key derived
    # from secret_key_base (config.analytics_id_salt), so it is stable,
    # reveals nothing and can't be linked back without the app's secret.
    def analytics_id
      OpenSSL::HMAC.hexdigest("SHA256", Authenticatable.analytics_key, id.to_s)
    end

    def self.analytics_key
      salt = RailsPlatform.config.analytics_id_salt
      @analytics_keys ||= {}
      @analytics_keys[salt] ||= Rails.application.key_generator.generate_key(salt, 32)
    end

    def email_confirmed? = email_confirmed_at.present?

    # What the browser that set an unconfirmed account's password keeps in
    # its session (EmailConfirmationBrowser): bound to that password, so a
    # newer sign-up for the address spends it, and always 64 characters, so
    # the session cookie's size says nothing about the account.
    def email_confirmation_browser_proof
      OpenSSL::HMAC.hexdigest("SHA256", Authenticatable.browser_proof_key,
        [ id, email_address, email_confirmed_at.to_i, password_salt ].join(":"))
    end

    def self.browser_proof_key
      @browser_proof_key ||= Rails.application.key_generator.generate_key("rails_platform email confirmation browser", 32)
    end

    def confirm_email!
      update!(email_confirmed_at: Time.current) unless email_confirmed?
    end

    # Emails the confirmation link (or, for a confirmed account, a note that
    # someone tried to sign up with it), at most every
    # CONFIRMATION_RESEND_AFTER and CONFIRMATION_EMAILS_PER_DAY times a day,
    # so sign-ups can't flood a mailbox. False when not sent. Checked and
    # stamped under the row's lock, so concurrent requests can't both pass.
    def send_email_confirmation!(locale = I18n.locale.to_s)
      with_lock do
        next false if email_confirmation_sent_at&.after?(CONFIRMATION_RESEND_AFTER.ago)

        key = "rails_platform:email-confirmations:#{id}:#{Date.current}"
        next false if RailsPlatform.cache_store.increment(key, 1, expires_in: 1.day).to_i > CONFIRMATION_EMAILS_PER_DAY

        update_columns(email_confirmation_sent_at: Time.current)
        mailer = RailsPlatform::EmailConfirmationsMailer
        (email_confirmed? ? mailer.already_registered(self, locale) : mailer.confirm(self, locale)).deliver_later
        true
      end
    end
  end
end
