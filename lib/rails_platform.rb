require "active_support"
require "active_support/core_ext/numeric/bytes"
require "active_support/core_ext/class/attribute_accessors"
require "active_support/core_ext/module/attribute_accessors"
require "bcrypt"
require "webauthn"
require "posthog"
require "posthog-rails"
require "rails_platform/version"
require "rails_platform/configuration"
require "rails_platform/routes"
require "rails_platform/filter_token_paths"
require "rails_platform/captcha"
require "rails_platform/captcha/turnstile"
require "rails_platform/analytics"
require "rails_platform/analytics/scrub"
require "rails_platform/analytics/relay"
require "rails_platform/analytics/auth_events"
require "rails_platform/engine"

# A shared foundation for Rails apps. Today: accounts (email and
# password, with passkeys and invitations behind flags). See README.md.
module RailsPlatform
  # Engine tables: rails_platform_sessions, _passkeys, _invitations.
  def self.table_name_prefix = "rails_platform_"

  class << self
    def config
      @config ||= Configuration.new
    end

    def configure
      yield config
    end

    # Resolved on each call, so a reloaded host model is picked up.
    def user_class
      config.user_class.constantize
    end

    # A boolean or a callable (e.g. a site setting the admin flips at runtime).
    def invite_only?
      value = config.invite_only
      value.respond_to?(:call) ? value.call : value
    end

    # Open sign-up: enabled in the config and the site not invite-only.
    def registration_open?
      config.registration && !invite_only?
    end

    # Publishes "<event>.rails_platform" (sign_in, sign_up, sign_out,
    # password_reset) for the host's analytics or extra cleanup.
    def instrument(event, payload = {})
      ActiveSupport::Notifications.instrument("#{event}.rails_platform", payload)
    end

    # Rate limits and email throttling; the host's cache unless configured.
    # A class name is looked up on use, once the app's code can load.
    def cache_store
      rate_limit_store || Rails.cache
    end

    # The configured rate-limit store, or nil.
    def rate_limit_store
      store = config.rate_limit_store
      store.is_a?(String) ? store.constantize : store
    end
  end
end
