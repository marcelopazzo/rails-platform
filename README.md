# rails_platform

A shared foundation for Rails apps that are built and run side by side.
Each app keeps its own features, layout and brand; what every app needs
the same way lives here, so a fix lands everywhere through one version
bump.

Today it ships **accounts** (email + password, with **passkeys**,
**invitations** and **Turnstile** switched on per app) and **analytics**
(PostHog: product events, error tracking, feature flags, behind a relay on
the app's own origin or PostHog's managed proxy).

| Feature | Flag | Default |
|---|---|---|
| Sign-in / sign-out, password reset, "sign out other sessions" | always on | |
| Open sign-up | `registration` | `true` |
| Email confirmation before the first sign-in | `email_confirmation` | `true` |
| Invite-only (sign-up only through invitations) | `invite_only` (bool or lambda) | `false` |
| Invitation links (email or shared) | `invitations` | `false` |
| Passkeys (WebAuthn) | `passkeys` | `false` |
| Cloudflare Turnstile on sign-in, sign-up and password reset | `captcha` (bool or lambda) | `false` |

Accounts come with session expiry (absolute and idle), per-account rate
limits, confirmation that never reveals which addresses are registered,
and a password reset that removes every other way back in.

## Installing in an app

```ruby
# Gemfile
gem "rails_platform", github: "marcelopazzo/rails-platform", tag: "v0.1.0"
```

```ruby
# app/models/user.rb
class User < ApplicationRecord
  include RailsPlatform::Authenticatable
end

# app/controllers/application_controller.rb
class ApplicationController < ActionController::Base
  include RailsPlatform::Authentication
end

# config/routes.rb (inside the locale scope, if the app has one)
rails_platform_routes

# config/initializers/rails_platform.rb
RailsPlatform.configure do |config|
  config.app_name = "My App"
  config.passkeys = true
  config.invitations = true
  config.invite_only = true # or -> { SiteSetting.invite_only? }
end
```

Then copy and run the migrations:

```sh
bin/rails rails_platform:install:migrations
bin/rails db:migrate
```

They create `rails_platform_sessions`, `rails_platform_passkeys` and
`rails_platform_invitations`, and add to `users` only the columns it lacks
(`email_address`, `password_digest`, `webauthn_id`, `email_confirmed_at`,
`email_confirmation_sent_at`, `invitation_id`). An app whose users table
calls the address `email` renames it to `email_address` first.
Rolling them back leaves the tables and columns in place: they may be the
app's own from before, and they hold its accounts.

Every controller now requires a signed-in account; public ones call
`allow_unauthenticated_access`. Controllers and views get `current_user`
and `authenticated?`.

### Accounts that already exist

An app that adopts the engine with accounts of its own fills two columns
in the same deploy, before sign-up opens:

- `email_confirmed_at`, for every account the app already trusts. While
  `config.email_confirmation` is on, an account without it counts as never
  confirmed: its next sign-in waits for the emailed link, and a sign-up for
  the same address replaces its password. Nobody gets in without the
  mailbox, but the owner would have to reset the password.
- `webauthn_id`, which is only set when an account is created:
  `User.where(webauthn_id: nil).find_each { it.update_column(:webauthn_id, WebAuthn.generate_user_id) }`.

### What the engine expects from the app

- `config.force_ssl = true` in production: the session cookie gets its
  `Secure` flag from it, and passkeys only work over HTTPS.
- `config.hosts` naming the app's own hosts in production, above all when
  `config.webauthn_rp_id` widens passkeys to a parent domain: a passkey's
  origin is checked against the host of the request, so the app must
  answer only for its own.
- A shared cache store (Solid Cache, Redis) in production: the rate limits
  on sign-in, sign-up, password reset, invitations and the analytics relay
  count there.
- Behind a CDN or another proxy with public addresses, its ranges in
  `config.action_dispatch.trusted_proxies` (added to
  `ActionDispatch::RemoteIp::TRUSTED_PROXIES`, which the setting replaces):
  the limits per address would otherwise count everyone behind it as one
  visitor.
- Nothing for the logs: the engine filters `password` and `token`
  parameters, and masks the tokens that travel in the path
  (`/passwords/<token>/edit`, `/invitations/<token>`,
  `/email_confirmations/<token>`) in the request line and in logged
  redirects, wherever the routes are mounted.

### Fitting into an app that already has accounts

**Routes in pieces.** `rails_platform_routes` takes route groups
(`sessions`, `other_sessions`, `registration`, `passwords`,
`email_confirmations`, `invitations`, `passkeys`) with `only:` or `except:`,
so an app can serve sign-in on a second host and the rest on its main one:

```ruby
constraints(SecondHost) { rails_platform_routes only: :sessions }
constraints(MainHost) { rails_platform_routes except: :sessions }
```

**The analytics relay** is drawn by the engine at
`config.analytics_relay_path`, outside any scope, unless
`config.analytics = false`. To put it under a constraint of the app's,
set `config.analytics_relay_route = false` and draw it there with
`rails_platform_analytics_relay`. With `config.analytics = false` the
engine also leaves posthog-rails alone, so an app keeps its own PostHog
setup until it moves to the engine's.

**The app's own `Current`.** The signed-in session lives in
`RailsPlatform::Current`. An app whose code reads `Current.user` points it
there:

```ruby
class Current < ActiveSupport::CurrentAttributes
  def session = RailsPlatform::Current.session
  def user = RailsPlatform::Current.user
end
```

**Outside controllers.** `RailsPlatform::Session.from_cookies(cookie_jar)`
returns the active session a request's cookie points to:

```ruby
# app/channels/application_cable/connection.rb
def connect
  self.current_user = RailsPlatform::Session.from_cookies(cookies)&.user || reject_unauthorized_connection
end

# config/routes.rb: an admin-only mount
constraints ->(request) { RailsPlatform::Session.from_cookies(request.cookie_jar)&.user&.admin? } do
  mount MissionControl::Jobs::Engine, at: "/jobs"
end
```

**OAuth providers** (Doorkeeper) sign the resource owner in the same way:

```ruby
resource_owner_authenticator do
  RailsPlatform::Session.from_cookies(cookies)&.user || begin
    session[:return_to_after_authenticating] = request.fullpath
    redirect_to(new_session_url)
    nil
  end
end
```

**Tables that already exist.** The create migrations skip tables already
there, so an app with its own sessions, passkeys or invitations renames
them to `rails_platform_*` in a migration that runs first, and keeps its
rows. A skipped table gets none of the engine's columns or indexes, so that
migration also brings the renamed table to the engine's shape (compare with
the create migration) and drops indexes the engine would add again.

**Extra work on account events.** The notifications are synchronous, so
cleanup that must happen with the event goes in a subscriber, e.g. revoking
OAuth grants on a password reset, or joining a pending team invitation on
sign-up:

```ruby
ActiveSupport::Notifications.subscribe("password_reset.rails_platform") do |event|
  OauthGrant.revoke_all_for!(event.payload[:user])
end

ActiveSupport::Notifications.subscribe("sign_up.rails_platform") do |event|
  user = event.payload[:user]
  TeamInvitation.pending.find_by(email: user.email_address)&.accept!(user)
end
```

**Where sign-in returns.** Only a page the browser navigated to is
remembered: the page itself for an HTML GET, or for a form submitted from a
page of this site, that page (never fetches, Turbo Frames, prefetches or
very long URLs). Only its path is kept, so the return always stays on the
host the visitor signed in on.

### Passkeys in the browser

The Stimulus controller is pinned by the engine as
`controllers/rails_platform/passkey_controller`, so apps on importmap with
`eagerLoadControllersFrom("controllers", application)` pick it up as
`rails-platform--passkey` (and the Turnstile one as
`rails-platform--captcha`). Put the account page's passkey list where it
fits:

```erb
<%= render "rails_platform/passkeys/manage" if RailsPlatform.config.passkeys %>
```

A passkey signs in on its own, so it must verify its user (biometrics or
a PIN) when it is added and every time it signs in. A security key that
only proves it was touched is refused.

After a password sign-in, someone without a passkey lands on a page that
offers to add one, then continues where the sign-in was going. They can
skip it ("Not now") or decline it for good on that browser. A browser
without passkey support skips it on its own. It only shows where the host
serving sign-in also serves the passkey routes. `config.passkey_offer =
false` turns it off (also handy in host tests that assert where a
password sign-in lands).

### Tailwind

The engine's views use plain Tailwind utilities. Let the app's build see
them by adding to `app/assets/tailwind/application.css`:

```css
@import "../builds/tailwind/rails_platform";
```

Link the app's stylesheets by name (`stylesheet_link_tag "tailwind",
"application"`): `stylesheet_link_tag :app` links every file in
`app/assets/builds`, the engine's Tailwind entry point included, whose
`@import` the browser can't resolve.

## Making it look like each app

The engine's controllers inherit the app's `ApplicationController` (and
mailers its `ApplicationMailer`), so pages render in the app's layout. To
restyle a page, copy it to the same path in the app
(`app/views/rails_platform/sessions/new.html.erb`) and edit it. Texts are
in `config/locales` (`en`, `pt-BR`, `es`, `fr`) under `rails_platform.*`, and an app
overrides any key in its own locale files.

## Hooks

| Need | How |
|---|---|
| Where sign-in lands | `config.after_sign_in_url = -> { dashboard_url }` |
| Where a new account lands | `config.after_sign_up_url = -> { onboarding_url }` |
| Where sign-out lands | `config.after_sign_out_url = -> { root_url }` |
| Closed sign-up goes elsewhere (a waitlist) | `config.registration_closed_url = -> { waitlist_url }` |
| Another captcha instead of Turnstile | `config.captcha_verifier = -> { my_check_ok? }`, plus its widget in `app/views/rails_platform/shared/_captcha.html.erb` |
| Skip an app gate on the account pages | `config.skip_callbacks = %i[require_invite_only_sign_in]` |
| Analytics, extra cleanup | subscribe to `sign_in`, `sign_up`, `sign_out`, `password_reset` `.rails_platform` notifications |

```ruby
ActiveSupport::Notifications.subscribe("sign_in.rails_platform") do |event|
  Analytics.capture(event.payload[:user], :sign_in, method: event.payload[:method])
end
```

## Turnstile

```ruby
config.captcha = true                       # or -> { !SiteSetting.captcha_paused? }
config.turnstile_theme = "dark"             # "auto" by default
# keys: TURNSTILE_SITE_KEY / TURNSTILE_SECRET_KEY, or set
# config.turnstile_site_key / config.turnstile_secret_key
```

It only turns on with both keys, so development and tests run without it.
If Cloudflare can't be reached the request passes (and is reported), so an
outage never locks anyone out; rate limits stay as the backstop. Add the
widget's origin to the app's CSP:

```ruby
policy.script_src :self, *RailsPlatform::Captcha.browser_origins
policy.frame_src  :self, *RailsPlatform::Captcha.browser_origins
```

Other public forms of the app can use it too: `include
RailsPlatform::VerifiesCaptcha` and `helper RailsPlatform::CaptchaHelper` in
the controller, `<%= rails_platform_captcha_widget %>` in the form and
`captcha_valid?` in the action.

## Analytics (PostHog)

On as soon as the app has a project key (`POSTHOG_API_KEY`, or
`config.posthog_api_key`); `config.analytics = false` (or a lambda) turns it
off. Region: `POSTHOG_HOST`, PostHog's EU cloud by default.

```erb
<%# app/views/layouts/application.html.erb %>
<%= tag.body data: rails_platform_analytics_data do %>
  ...
<% end %>
```

```ruby
# Server events and feature flags
RailsPlatform::Analytics.capture(current_user, :document_uploaded, kind: "pdf")
RailsPlatform::Analytics.feature_enabled?(:new_dashboard, current_user)

# CSP violation reports, through the relay
policy.report_uri RailsPlatform::Analytics.csp_report_uri if RailsPlatform::Analytics.configured?
```

What the engine sets up:

- **posthog-js**, vendored (full no-external build), loaded on demand only
  when PostHog is on, talking to PostHog through `/relay` on the app's own
  origin (`config.analytics_relay_path`), so ad blockers and the CSP need no
  third-party host, or through a [managed proxy](#managed-proxy). No session
  recording, autocapture, heatmaps, dead clicks, console logs, product tours,
  conversations or site apps, whatever the project's settings in PostHog say.
- **The relay** reaches only PostHog's two hosts and sends no cookies. It
  takes only plain paths (no empty, dot or percent-encoded segments),
  serves remote config for this app's project key only, and everything
  outside PostHog's static files comes back as JSON or plain text with
  `nosniff`, so nothing PostHog hosts for other customers can run or
  render on the app's origin. Each request holds a web thread until PostHog
  answers, so an address gets 120 a minute (CSP reports counted apart),
  then a 429.
- **Error tracking** through posthog-rails: unhandled exceptions and
  `Rails.error` reports, each failed job captured once.
- **Privacy**: users are known only by `analytics_id`, an HMAC of their id;
  every event, in the browser and on the server, goes through the same
  scrubber (emails, CPF/CNPJ, cards, phones, CEPs, amounts, tokens, names; URLs reduced to
  their shape). Add the app's own with `config.analytics_sensitive_keys`,
  `config.analytics_masked_path_segments` and `config.analytics_text_masks`
  (`{ "regex source" => "[REPLACEMENT]" }`, applied before the defaults to
  every string; the sources run in the browser too, so keep to syntax Ruby
  and JavaScript share: no flags or inline `(?i)` (write `[Aa]`), no `\A`
  / `\z`, and `\b` and `\d` only around ASCII; the browser skips a source
  it cannot compile).
- **Account events** (`sign_in`, `sign_up`, `sign_out`, `password_reset`)
  captured automatically; `config.analytics_auth_events = false` to skip.
- **Who an error happened to**: the signed-in user by default. An app that
  also authenticates API tokens sets `config.analytics_current_user` to a
  lambda returning that user as well.

`analytics_id` is derived with `config.analytics_id_salt`. An app that
already identifies people in PostHog under a salt of its own sets it
there, so they carry over unchanged. An app that moves its PostHog setup
here deletes its own analytics classes, relay route, initializer and
vendored posthog-js.

### Managed proxy

The relay spends the app's own web threads on analytics. PostHog Cloud's
[managed reverse proxy](https://posthog.com/docs/advanced/proxy/managed-reverse-proxy)
(free) takes that load off the app. To move an app to it:

1. Create the proxy in PostHog (organization settings) for a subdomain with
   a neutral name (`e.example.com`: ad blockers catch "analytics",
   "tracking" or "posthog"), and point a CNAME at the target it gives, not
   proxied by the DNS provider. Wait until PostHog shows it as live.
2. Allow it in the app's CSP. posthog-js is served by the app and only
   fetches from the proxy, so `connect-src` is enough:

   ```ruby
   policy.connect_src :self, *RailsPlatform::Analytics.browser_origins
   ```

3. Set `POSTHOG_PROXY_HOST=https://e.example.com`. Prefer the variable to
   `config.posthog_proxy_host`: Rails runs `content_security_policy.rb`
   before `rails_platform.rb`, so a value set there comes too late for the
   line above.

`POSTHOG_HOST` stays as it is: server events go straight to PostHog. The
relay then answers 404 to everything but CSP reports, which keep going
through it because browsers build them outside posthog-js and only the
relay scrubs them. Pages opened before the switch send nothing more until
they reload. Unsetting the variable goes back to the relay.

## Invitations

```sh
bin/rails rails_platform:invite EMAIL=someone@example.com LOCALE=pt-BR
bin/rails rails_platform:invite_link USES=5 DAYS=7
bin/rails rails_platform:prune_sessions   # schedule daily
```

Or from code: `RailsPlatform::Invitation.email!(email:, created_by:)` and
`RailsPlatform::Invitation.link!(max_uses:, valid_days:)`.

A spent, revoked or unknown link goes to sign-in on an open site. While
sign-up is closed it goes to `registration_closed_url`, with the app's
`rails_platform.invitations.unusable_closed` text when it has one (e.g. "join
the waitlist"), else the generic `unusable`.

## Developing

```sh
bundle install
bin/rails db:test:prepare
bin/rails test
bin/rubocop
```

Tests run against the dummy app in `test/dummy`.

## Releasing

Tag a version (`v0.2.0`) after merging; each app bumps its `tag:` in a
PR. Breaking changes bump the minor version while below 1.0.

## Roadmap

1. Accounts engine (this release).
2. Analytics (PostHog).
3. Shared CI and deploy workflows (`workflow_call`) and the bundle action.
4. Shared RuboCop config (`inherit_gem`), `puma.rb` and baseline
   initializers (rack-attack).
5. A `rails new -m` template for new apps.

## License

[MIT](LICENSE). Built for its author's own apps and shared as is: no
warranty, no support, and it may change without notice. The vendored
posthog-js (`vendor/javascript`) keeps its own license, Apache-2.0 and MIT,
in `vendor/javascript/posthog-js.LICENSE`.
