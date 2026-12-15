require "test_helper"

class AnalyticsRelayTest < ActiveSupport::TestCase
  Relay = RailsPlatform::Analytics::Relay

  setup { @calls = [] }

  test "events and flags go to the ingest host, config and static files to the assets host" do
    relay = Relay.new(http: recorder)

    assert_equal "https://eu.i.posthog.com/e/?compression=gzip-js&ver=1", relay.upstream_uri("/e/", "compression=gzip-js&ver=1").to_s
    assert_equal "https://eu-assets.i.posthog.com/array/phc_key/config", relay.upstream_uri("/array/phc_key/config", "").to_s
    assert_equal "https://eu-assets.i.posthog.com/static/recorder.js", relay.upstream_uri("/static/recorder.js", nil).to_s
  end

  test "follows the configured region" do
    with_config(posthog_host: "https://us.i.posthog.com/") do
      assert_equal "https://us-assets.i.posthog.com/array/k/config", Relay.new(http: recorder).upstream_uri("/array/k/config", nil).to_s
      assert_equal "https://us.posthog.com", RailsPlatform::Analytics.ui_host
    end
  end

  test "the upstream host can't be changed through the path" do
    relay = Relay.new(http: recorder)

    assert_equal "eu.i.posthog.com", relay.upstream_uri("//evil.example/e/", nil).host
    assert_equal "eu.i.posthog.com", relay.upstream_uri("/@evil.example/e/", nil).host
  end

  test "only the payload headers, the SDK's headers, a project token and the visitor's address go along" do
    relay = Relay.new(http: recorder)
    relay.forward(method: "POST", path: "/e/", query: "ip=0", body: "gz", client_ip: "203.0.113.7",
      headers: { "Content-Type" => "text/plain", "Content-Encoding" => nil, "User-Agent" => "Firefox", "Cookie" => "session=1",
        "PostHog-Sdk-Info" => "web/1.5", "Authorization" => "Bearer phc_abc123" })
    relay.forward(method: "POST", path: "/e/", query: nil, body: "x", client_ip: "203.0.113.7",
      headers: { "Authorization" => "Bearer phx_personal" })

    method, uri, headers, body = @calls.first
    assert_equal [ "POST", "https://eu.i.posthog.com/e/?ip=0", "gz" ], [ method, uri.to_s, body ]
    assert_equal({ "Content-Type" => "text/plain", "User-Agent" => "Firefox", "PostHog-Sdk-Info" => "web/1.5",
      "Authorization" => "Bearer phc_abc123", "X-Forwarded-For" => "203.0.113.7" }, headers)
    assert_not @calls.second.third.key?("Authorization")
  end

  private
    def recorder
      ->(*args) { @calls << args; Relay::Response.new(status: 200, headers: {}, body: "") }
    end
end
