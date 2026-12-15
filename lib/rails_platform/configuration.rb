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
    # New accounts confirm their address by email before signing in.
    attr_accessor :email_confirmation
    attr_accessor :min_password_length
    # Passkeys: the name browsers show, and an optional parent domain so one
    # passkey works across subdomains (e.g. "example.com").
    attr_accessor :app_name, :webauthn_rp_id
    # Where to go after signing in, when no page asked for it. A lambda run
    # in the controller (so route helpers work); nil means root_url.
    attr_accessor :after_sign_in_url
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
    # Store for rate limits; nil means Rails.cache.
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
      @email_confirmation = true
      @min_password_length = 10
      @app_name = nil
      @webauthn_rp_id = nil
      @after_sign_in_url = nil
      @registration_closed_url = nil
      @captcha = false
      @turnstile_site_key = ENV["TURNSTILE_SITE_KEY"].presence
      @turnstile_secret_key = ENV["TURNSTILE_SECRET_KEY"].presence
      @turnstile_theme = "auto"
      @captcha_verifier = nil
      @skip_callbacks = []
      @rate_limit_store = nil
      @session_max_age = 1.year
      @session_idle_timeout = 90.days
      @session_cookie = :session_id
    end
  end
end
