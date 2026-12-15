require "test_helper"

class EngineTest < ActiveSupport::TestCase
  test "tailwindcss-rails finds the engine's stylesheet under its name" do
    assert_equal "rails_platform", RailsPlatform::Engine.engine_name
    assert RailsPlatform::Engine.root.join("app/assets/tailwind/rails_platform/engine.css").exist?
  end

  test "the rate limit store can be named, for an app class initializers can't load yet" do
    Object.const_set(:NamedRateLimitStore, Module.new)

    with_config(rate_limit_store: "NamedRateLimitStore") do
      assert_equal NamedRateLimitStore, RailsPlatform::ApplicationController.rate_limit_store_options[:store]
      assert_equal NamedRateLimitStore, RailsPlatform.cache_store, "and the email throttle uses it too"
    end
  ensure
    Object.send(:remove_const, :NamedRateLimitStore) if Object.const_defined?(:NamedRateLimitStore)
  end
end
