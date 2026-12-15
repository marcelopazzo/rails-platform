# Registers as "rails-platform--passkey" under stimulus-loading's
# eagerLoadControllersFrom("controllers", application).
pin_all_from RailsPlatform::Engine.root.join("app/javascript/rails_platform/controllers"), under: "controllers/rails_platform", to: "rails_platform/controllers"
