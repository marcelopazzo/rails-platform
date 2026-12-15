module RailsPlatform
  # A way in while the site is invite-only: an email invitation (one use,
  # mailed to `email` in its `locale`) or a shared link (up to `max_uses`).
  # An email invitation expires after TTL; a link after the `valid_days`
  # chosen for it (one of LINK_VALID_DAYS, TTL when none is given). Both end
  # earlier when revoked. The account remembers the invitation it used.
  class Invitation < ApplicationRecord
    TTL = 7.days
    MAX_LINK_USES = 100
    LINK_VALID_DAYS = [ 1, 7, 14, 30 ].freeze

    has_secure_token
    # How long a new link lasts, in days; only read when it's created.
    attribute :valid_days, :integer
    belongs_to :created_by, class_name: RailsPlatform.config.user_class, optional: true
    has_many :users, class_name: RailsPlatform.config.user_class, foreign_key: :invitation_id,
      dependent: :nullify, inverse_of: :invitation

    normalizes :email, with: ->(email) { email.strip.downcase.presence }

    validates :email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_nil: true
    validates :max_uses, numericality: { only_integer: true, in: 1..MAX_LINK_USES }
    validates :max_uses, numericality: { equal_to: 1 }, if: :email?
    validates :valid_days, inclusion: { in: LINK_VALID_DAYS }, allow_nil: true
    validates :valid_days, absence: true, if: :email?
    validates :locale, inclusion: { in: -> { I18n.available_locales.map(&:to_s) } }

    before_validation { self.locale ||= I18n.default_locale.to_s }
    before_validation { self.expires_at ||= (valid_days&.days || TTL).from_now }

    scope :usable, -> { where(revoked_at: nil).where(expires_at: Time.current..).where("uses_count < max_uses") }

    # Creates an email invitation and mails its link.
    def self.email!(email:, locale: nil, created_by: nil)
      locale = locale.to_s.presence_in(I18n.available_locales.map(&:to_s)) || I18n.default_locale.to_s
      invitation = new(email:, locale:, created_by:)
      # A blank address normalizes to nil, which would mean a shared link.
      if invitation.email.nil?
        invitation.errors.add(:email, :blank)
        raise ActiveRecord::RecordInvalid, invitation
      end
      invitation.save!
      InvitationsMailer.invite(invitation).deliver_later
      invitation
    end

    # Creates a shared link anyone can sign up through, up to max_uses times.
    def self.link!(max_uses: 1, valid_days: nil, created_by: nil)
      create!(max_uses:, valid_days:, created_by:)
    end

    def email? = email.present?

    # :active, :used_up, :expired or :revoked.
    def state
      if revoked_at then :revoked
      elsif expires_at <= Time.current then :expired
      elsif uses_count >= max_uses then :used_up
      else :active
      end
    end

    def usable? = state == :active

    def revoke!
      update!(revoked_at: Time.current) unless revoked_at
    end

    # Signs up an account through this invitation, spending one use; the row
    # is locked so two people can't share the last one. Nil when the
    # invitation can't be used; otherwise the user, saved or with its errors.
    def redeem(user_attributes)
      with_lock do
        next unless usable?

        users.build(user_attributes).tap do |user|
          # An email invitation reached that mailbox: accepted with that
          # address, it's already confirmed.
          user.email_confirmed_at = Time.current if email? && user.email_address == user.class.normalize_value_for(:email_address, email)
          increment!(:uses_count) if user.save
        end
      end
    end
  end
end
