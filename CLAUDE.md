# CLAUDE.md

`rails_platform` is a Rails engine shared by several apps. README.md is the
reference for what it does and how an app installs it; keep it current in
the same change.

## Commands

```sh
bin/rails db:test:prepare
bin/rails test                                   # all tests, against test/dummy
bin/rails test test/controllers/sessions_controller_test.rb:20
bin/rubocop
```

In an engine `bin/rails test` cannot be chained after a task: run
`db:test:prepare` as its own command. Ruby version: `.ruby-version`.

## How it is built

- **Not an isolated engine.** Controllers inherit the host's
  `ApplicationController`, mailers its `ApplicationMailer`, and routes are
  drawn into the host's route set by `rails_platform_routes`. Pages render
  in the host's layout.
- **The host owns `User`** and includes `RailsPlatform::Authenticatable`;
  its `ApplicationController` includes `RailsPlatform::Authentication`.
  Engine tables are prefixed `rails_platform_`.
- **Everything optional is a flag** in `RailsPlatform::Configuration`
  (`lib/rails_platform/configuration.rb`), off unless every app wants it.
  A flag that can change at runtime also accepts a lambda.
- External services sit behind a swap point (`Captcha.client`,
  `Analytics.client`, `Relay.http`) so tests never reach the network.

## Rules

- **Stay generic.** No app names, domains, hosts or business rules of the
  apps that use the engine, in code, tests, docs or commit messages. What
  differs per app becomes configuration.
- **Route helpers take keyword arguments** (`edit_password_path(token:)`):
  hosts may draw the routes inside an optional `(:locale)` scope, where a
  positional argument would fill the locale.
- **Account pages never reveal whether an address has an account**: same
  response, same redirect, same session size, with or without one.
- **Secrets stay out of logs and analytics.** Tokens travel in paths, so a
  new token route is added to `FilterTokenPaths::TOKEN_PATH`.
- User-facing text goes through I18n, in every locale under
  `config/locales`.
- Migrations add only what is missing, so they run on a fresh app and on
  one that already has a `users` table.
- Every change comes with tests, including one for the failure or abuse
  case it guards against.

## Analytics

- `Analytics::Scrub` (Ruby) and `analytics_scrub.js` apply the same rules;
  change both together. `scrub_parity_test.rb` runs the JS in Node and
  compares.
- The relay returns nothing that can run or render on the app's origin
  except PostHog's own static files, and takes only plain paths, since
  PostHog's edge normalizes paths after the checks here; keep it that way.
- CSP reports always go through the relay, also with a managed proxy: only
  the relay scrubs them.
- What posthog-js captures or shows is pinned in `analytics.js`, never
  left to the project's settings in PostHog. When updating posthog-js,
  check its defaults for features that remote config can switch on.
- `vendor/javascript/posthog-js.js` is the npm package's
  `dist/module.full.no-external.js`, unmodified below its two header
  lines. Update it from the tarball, never by hand.
  `posthog-js.LICENSE` beside it carries the package's LICENSE and a note on
  those changes; it changes only if the package's LICENSE does.
