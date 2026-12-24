require "test_helper"

class AnalyticsTest < ActiveSupport::TestCase
  Analytics = RailsPlatform::Analytics

  setup { Analytics.client = nil }
  teardown { Analytics.client = nil }

  test "off without a key, or with the flag off; the null client sends nothing" do
    assert_not Analytics.configured?
    assert_instance_of Analytics::Null, Analytics.client
    assert_nil Analytics.capture(users(:one), :signed_in)
    assert_nil Analytics.csp_report_uri

    with_config(posthog_api_key: "phc_test", analytics: -> { false }) { assert_not Analytics.configured? }
  end

  test "uses PostHog once a key is configured" do
    with_config(posthog_api_key: "phc_test") do
      assert Analytics.configured?
      assert_instance_of Analytics::Posthog, Analytics.client
      assert_equal "/relay/report/?token=phc_test", Analytics.csp_report_uri
    end
  end

  test "without a proxy the browser talks to the relay, and the CSP needs no origin" do
    with_config(posthog_api_key: "phc_test") do
      assert_equal "/relay", Analytics.browser_host
      assert_empty Analytics.browser_origins
    end
  end

  test "with a proxy the browser talks to it, and CSP reports stay on the relay" do
    with_config(posthog_api_key: "phc_test", posthog_proxy_host: "https://e.example.com/") do
      assert_equal "https://e.example.com", Analytics.browser_host
      assert_equal [ "https://e.example.com" ], Analytics.browser_origins
      assert_equal "/relay/report/?token=phc_test", Analytics.csp_report_uri
      assert_equal "https://eu.posthog.com", Analytics.ui_host
      assert_equal "https://eu.i.posthog.com", Analytics.host, "the server still talks to PostHog itself"
    end
  end

  test "a proxy named without its scheme is still an absolute https URL" do
    with_config(posthog_proxy_host: "e.example.com") { assert_equal "https://e.example.com", Analytics.browser_host }
    with_config(posthog_proxy_host: "") { assert_equal "/relay", Analytics.browser_host }
  end

  test "the CSP allows the proxy while analytics is paused, but not without a key" do
    with_config(posthog_proxy_host: "https://e.example.com") do
      assert_empty Analytics.browser_origins
      with_config(posthog_api_key: "phc_test", analytics: -> { false }) do
        assert_equal [ "https://e.example.com" ], Analytics.browser_origins
      end
      with_config(posthog_api_key: "phc_test", analytics: false) { assert_empty Analytics.browser_origins }
    end
  end

  # A CSP source with a path matches that exact path only.
  test "the CSP gets the proxy's origin, without its path" do
    with_config(posthog_api_key: "phc_test", posthog_proxy_host: "https://e.example.com:8443/in") do
      assert_equal "https://e.example.com:8443/in", Analytics.browser_host
      assert_equal [ "https://e.example.com:8443" ], Analytics.browser_origins
    end
  end

  test "capture and feature flags go through the client" do
    fake = Analytics.client = FakeAnalyticsClient.new

    Analytics.capture(users(:one), :document_uploaded, kind: "pdf")
    assert_equal [ [ users(:one), "document_uploaded", { "kind" => "pdf" } ] ], fake.events, "keys as strings"
    assert Analytics.feature_enabled?(:beta, users(:one))
    assert_not Analytics.feature_enabled?(:beta, nil), "anonymous visitors get no flags"
  end

  test "the PostHog client identifies a user only by the anonymous id, and anonymous events make no person" do
    captured = []
    fake_posthog = Object.new
    fake_posthog.define_singleton_method(:capture) { |attrs| captured << attrs }
    client_was = PostHog.client
    PostHog.client = fake_posthog
    begin
      Analytics::Posthog.new.capture(users(:one), "signed_in", {})
      Analytics::Posthog.new.capture(nil, "landing_viewed", {})
    ensure
      PostHog.client = client_was
    end

    assert_equal users(:one).analytics_id, captured.first[:distinct_id]
    assert_not_includes captured.to_s, users(:one).email_address
    assert_equal false, captured.second[:properties]["$process_person_profile"]
  end

  test "analytics_id is an HMAC under the default salt, and follows the configured one" do
    expected_key = Rails.application.key_generator.generate_key("analytics distinct id", 32)
    assert_equal OpenSSL::HMAC.hexdigest("SHA256", expected_key, users(:one).id.to_s), users(:one).analytics_id

    id = users(:one).analytics_id
    assert_match(/\A\h{64}\z/, id)
    assert_equal id, User.find(users(:one).id).analytics_id
    assert_not_equal users(:two).analytics_id, id

    with_config(analytics_id_salt: "another salt") { assert_not_equal id, users(:one).analytics_id }
  end

  test "error tracking captures failed jobs once, through Rails.error" do
    assert PostHog::Rails.config.auto_capture_exceptions
    assert_not PostHog::Rails.config.auto_instrument_active_job
    assert_equal :analytics_id, PostHog::Rails.config.user_id_method
  end

  test "errors are reported for the signed-in user, or whoever the app resolves" do
    resolver = PostHog::Rails.config.current_user_resolver
    RailsPlatform::Current.session = RailsPlatform::Session.new(user: users(:one))
    assert_equal users(:one), resolver.call

    with_config(analytics_current_user: -> { users(:two) }) { assert_equal users(:two), resolver.call }
  ensure
    RailsPlatform::Current.reset
  end

  test "the browser pins off what would send page content or raw URLs" do
    source = RailsPlatform::Engine.root.join("app/javascript/rails_platform/lib/analytics.js").read

    %w[autocapture rageclick capture_heatmaps capture_dead_clicks opt_in_site_apps].each do |option|
      assert_match(/^\s*#{option}: false,/, source, "#{option} must not follow PostHog's project settings")
    end
    %w[disable_session_recording disable_web_experiments disable_product_tours disable_conversations].each do |option|
      assert_match(/^\s*#{option}: true,/, source, "#{option} must not follow PostHog's project settings")
    end
    assert_includes source, "logs: { captureConsoleLogs: false, beforeSend: () => null },"
    assert_match(/^\s*disable_beacon: \/\^https\?:\/i\.test\(host\),/, source, "beacons would take the parent domain's cookies to the proxy")
  end
end
