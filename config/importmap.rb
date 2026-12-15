# Registers as "rails-platform--passkey", "--captcha" and "--analytics" under
# stimulus-loading's eagerLoadControllersFrom("controllers", application).
pin_all_from RailsPlatform::Engine.root.join("app/javascript/rails_platform/controllers"), under: "controllers/rails_platform", to: "rails_platform/controllers"
pin_all_from RailsPlatform::Engine.root.join("app/javascript/rails_platform/lib"), under: "rails_platform/lib", to: "rails_platform/lib"
# posthog-js, vendored full no-external build (vendor/javascript). Not
# preloaded: rails_platform/lib/analytics imports it only when PostHog is on.
pin "posthog-js", to: "posthog-js.js", preload: false
