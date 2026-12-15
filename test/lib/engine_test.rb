require "test_helper"

class EngineTest < ActiveSupport::TestCase
  test "tailwindcss-rails finds the engine's stylesheet under its name" do
    assert_equal "rails_platform", RailsPlatform::Engine.engine_name
    assert RailsPlatform::Engine.root.join("app/assets/tailwind/rails_platform/engine.css").exist?
  end
end
