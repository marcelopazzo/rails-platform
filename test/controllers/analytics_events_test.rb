require "test_helper"

class AnalyticsEventsTest < ActionDispatch::IntegrationTest
  setup { @fake = RailsPlatform::Analytics.client = FakeAnalyticsClient.new }
  teardown { RailsPlatform::Analytics.client = nil }

  test "account events reach analytics with the method, and nothing personal" do
    sign_in_as users(:one)
    sign_out

    assert_equal [ [ users(:one), "sign_in", { "method" => "password" } ], [ users(:one), "sign_out", {} ] ], @fake.events
  end

  test "the app can turn the automatic events off" do
    with_config(analytics_auth_events: false) { sign_in_as users(:one) }
    assert_empty @fake.events
  end

  test "the layout's body starts posthog-js only while it is on, identifying signed-in users" do
    get about_path
    assert_select "body[data-controller]", 0

    with_config(posthog_api_key: "phc_test", analytics_masked_path_segments: { "players" => ":handle" }) do
      get new_session_path
      assert_select "body[data-controller='rails-platform--analytics'][data-rails-platform--analytics-key-value='phc_test']"
      assert_select "body[data-rails-platform--analytics-host-value='/relay']"
      assert_select "body[data-rails-platform--analytics-distinct-id-value]", 0
      assert_select "body[data-rails-platform--analytics-masked-segments-value=?]", { "players" => ":handle" }.to_json

      sign_in_as users(:one)
      get account_path
      assert_select "body[data-rails-platform--analytics-distinct-id-value=?]", users(:one).analytics_id
    end
  end

  test "posthog-js is pointed at the proxy when there is one" do
    with_config(posthog_api_key: "phc_test", posthog_proxy_host: "https://e.example.com") do
      get new_session_path
      assert_select "body[data-rails-platform--analytics-host-value='https://e.example.com']"
      assert_select "body[data-rails-platform--analytics-ui-host-value='https://eu.posthog.com']"
    end
  end
end
