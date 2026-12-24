module RailsPlatform
  # Every switch an app can flip in config/initializers/rails_platform.rb.
  class Configuration
    # The host's account model; it must `include RailsPlatform::Authenticatable`.
    attr_accessor :user_class
    # Engine controllers inherit from this, so they render in the host's
    # layout and brand. Mailers likewise from parent_mailer.
    attr_accessor :parent_controller, :parent_mailer
    # Open sign-up with email and password.
    attr_accessor :registration
    # Only invitation links create accounts. true/false, or a callable.
    attr_accessor :invite_only
    # Invitation links (email or shared) at all.
    attr_accessor :invitations
    # Sign-in and sign-up through passkeys (WebAuthn).
    attr_accessor :passkeys
    # With passkeys on, a password sign-in by someone without a passkey
    # stops at a page offering to add one (skippable, or declined for good
    # on that browser).
    attr_accessor :passkey_offer
    # New accounts confirm their address by email before signing in.
    attr_accessor :email_confirmation
    attr_accessor :min_password_length
    # Passkeys: the name browsers show, and an optional parent domain so one
    # passkey works across subdomains (e.g. "example.com").
    attr_accessor :app_name, :webauthn_rp_id
    # Where to go after signing in, when no page asked for it. A lambda run
    # in the controller (so route helpers work); nil means root_url.
    attr_accessor :after_sign_in_url
    # Where a new account lands (e.g. onboarding), ahead of any page that
    # asked for sign-in; nil means wherever a sign-in would. And where
    # signing out goes; nil means the sign-in page. Lambdas, like above.
    attr_accessor :after_sign_up_url, :after_sign_out_url
    # Where sign-up sends visitors while it is closed (e.g. a waitlist).
    # A lambda run in the controller; nil means the sign-in page.
    attr_accessor :registration_closed_url
    # Cloudflare Turnstile on the public forms (sign-in, sign-up, password
    # reset). true/false, or a callable (e.g. an admin pause); it only takes
    # effect with both keys set, which default to TURNSTILE_SITE_KEY and
    # TURNSTILE_SECRET_KEY. Theme: "auto", "light" or "dark".
    attr_accessor :captcha, :turnstile_site_key, :turnstile_secret_key, :turnstile_theme
    # A different captcha altogether: a lambda run in the controller,
    # returning true when it passes (replaces Turnstile), with its widget in
    # the host's app/views/rails_platform/shared/_captcha.html.erb.
    attr_accessor :captcha_verifier
    # Callbacks the host's ApplicationController adds that the engine's
    # public pages must skip (e.g. an invite-only gate).
    attr_accessor :skip_callbacks
    # PostHog: product analytics, error tracking and feature flags. On when
    # `analytics` is true (or a lambda returning true) and the project key
    # is set (POSTHOG_API_KEY); the host defaults to PostHog's EU cloud
    # (POSTHOG_HOST). Without a proxy (below) the browser reaches PostHog
    # only through the app's own relay_path, so ad blockers and the CSP
    # need no third-party origin.
    attr_accessor :analytics, :posthog_api_key, :posthog_host, :analytics_relay_path
    # PostHog's managed reverse proxy, on a subdomain of the app's
    # ("https://e.example.com"; POSTHOG_PROXY_HOST). With it the browser
    # skips the relay, which then takes only CSP reports, and the app's CSP
    # must allow it (Analytics.browser_origins, in connect-src).
    attr_accessor :posthog_proxy_host
    # The engine draws the relay route itself; false leaves it to the host
    # (`rails_platform_analytics_relay` in its routes).
    attr_accessor :analytics_relay_route
    # Users are known to PostHog only by an HMAC of their id under a key
    # derived from secret_key_base with this salt. Changing it gives every
    # user a new id, so an app that already identifies people keeps its own.
    attr_accessor :analytics_id_salt
    # Extra property keys whose values never leave the app (regex sources,
    # matched case-insensitively, also in the browser), and URL path
    # segments masked after a given segment (e.g. { "players" => ":handle" }
    # turns /players/john into /players/:handle).
    attr_accessor :analytics_sensitive_keys, :analytics_masked_path_segments
    # Extra value masks for any string an event carries, ahead of the
    # defaults: { "regex source" => "[REPLACEMENT]" }. The sources run in
    # the browser too, so keep to syntax Ruby and JavaScript share.
    attr_accessor :analytics_text_masks
    # posthog-js surveys; off by default.
    attr_accessor :analytics_surveys
    # Capture sign_in, sign_up, sign_out and password_reset automatically.
    attr_accessor :analytics_auth_events
    # Who a server-side exception is reported for; defaults to the signed-in
    # user. An app that also authenticates by API token returns that user too.
    attr_accessor :analytics_current_user
    # Store for rate limits; nil means Rails.cache. An app class can be given
    # by name ("RateLimitStore"), since initializers run before it can load.
    attr_accessor :rate_limit_store
    # Session lifetime: absolute and idle.
    attr_accessor :session_max_age, :session_idle_timeout
    # The signed cookie holding the session id.
    attr_accessor :session_cookie

    def initialize
      @user_class = "User"
      @parent_controller = "ApplicationController"
      @parent_mailer = "ApplicationMailer"
      @registration = true
      @invite_only = false
      @invitations = false
      @passkeys = false
      @passkey_offer = true
      @email_confirmation = true
      @min_password_length = 10
      @app_name = nil
      @webauthn_rp_id = nil
      @after_sign_in_url = nil
      @after_sign_up_url = nil
      @after_sign_out_url = nil
      @registration_closed_url = nil
      @captcha = false
      @turnstile_site_key = ENV["TURNSTILE_SITE_KEY"].presence
      @turnstile_secret_key = ENV["TURNSTILE_SECRET_KEY"].presence
      @turnstile_theme = "auto"
      @captcha_verifier = nil
      @skip_callbacks = []
      @rate_limit_store = nil
      @analytics = true
      @posthog_api_key = ENV["POSTHOG_API_KEY"].presence
      @posthog_host = ENV["POSTHOG_HOST"].presence || "https://eu.i.posthog.com"
      @posthog_proxy_host = ENV["POSTHOG_PROXY_HOST"].presence
      @analytics_relay_path = "/relay"
      @analytics_relay_route = true
      @analytics_id_salt = "analytics distinct id"
      @analytics_sensitive_keys = []
      @analytics_masked_path_segments = {}
      @analytics_text_masks = {}
      @analytics_surveys = false
      @analytics_auth_events = true
      @analytics_current_user = -> { RailsPlatform::Current.user }
      @session_max_age = 1.year
      @session_idle_timeout = 90.days
      @session_cookie = :session_id
    end
  end
end
