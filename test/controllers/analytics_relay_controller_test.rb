require "test_helper"

class AnalyticsRelayControllerTest < ActionDispatch::IntegrationTest
  Relay = RailsPlatform::Analytics::Relay

  setup do
    @http_was = Relay.http
    @calls = []
    calls = @calls
    Relay.http = lambda do |method, uri, headers, body|
      calls << { method:, uri:, headers:, body: }
      Relay::Response.new(status: 200, headers: { "Content-Type" => "application/json", "Cache-Control" => "no-store" }, body: '{"status":1}')
    end
  end

  teardown { Relay.http = @http_was }

  def with_posthog(&) = with_config(posthog_api_key: "phc_test", &)

  test "404 and nothing relayed while PostHog is off" do
    post "/relay/e/", params: "{}", headers: { "Content-Type" => "application/json" }

    assert_response :not_found
    assert_empty @calls
  end

  test "relays an event batch byte for byte with only the allowed headers, without a session" do
    body = "\x1F\x8B\x08binary-gzip-payload".b
    with_posthog do
      post "/relay/e/?compression=gzip-js&ver=1.458.9", params: body, headers: {
        "Content-Type" => "text/plain", "Content-Encoding" => "gzip", "User-Agent" => "Mozilla/5.0 test",
        "Cookie" => "session_id=secret", "Referer" => "https://app.example.com/payables/1"
      }
    end

    assert_response :success
    assert_equal '{"status":1}', response.body
    assert_equal "no-store", response.headers["Cache-Control"]
    call = @calls.sole
    assert_equal "https://eu.i.posthog.com/e/?compression=gzip-js&ver=1.458.9", call[:uri].to_s
    assert_equal body, call[:body].b
    assert_equal %w[Content-Encoding Content-Type User-Agent X-Forwarded-For], call[:headers].keys.sort
  end

  test "scrubs a CSP report before it leaves, and refuses one that isn't JSON" do
    report = { "csp-report" => {
      "document-uri" => "https://app.example.com/payables/42?q=maria@example.com",
      "blocked-uri" => "https://evil.example/x.js?account=98765-4",
      "script-sample" => "alert('maria@example.com R$ 1.234,56')"
    } }
    with_posthog do
      post "/relay/report/?token=phc_test", params: report.to_json, headers: { "Content-Type" => "application/csp-report" }
      assert_response :success

      post "/relay/report/?token=phc_test", params: "not json", headers: { "Content-Type" => "application/csp-report" }
      assert_response :bad_request
    end

    sent = JSON.parse(@calls.sole[:body])["csp-report"]
    assert_equal "https://app.example.com/payables/:id", sent["document-uri"]
    assert_equal "https://evil.example/x.js", sent["blocked-uri"]
    assert_equal "alert('[EMAIL] [AMOUNT]')", sent["script-sample"]
  end

  test "relays a form-encoded flags body intact, and keeps it out of the log" do
    body = "data=c2VjcmV0LXBheWxvYWQ%3D"
    log = StringIO.new
    logger_was = ActionController::Base.logger
    ActionController::Base.logger = ActiveSupport::Logger.new(log)
    begin
      with_posthog { post "/relay/flags/?v=4&compression=base64", params: body, headers: { "Content-Type" => "application/x-www-form-urlencoded" } }
    ensure
      ActionController::Base.logger = logger_was
    end

    assert_equal body, @calls.sole[:body]
    assert_equal "https://eu.i.posthog.com/flags/?v=4&compression=base64", @calls.sole[:uri].to_s
    assert_not_includes log.string, "c2VjcmV0LXBheWxvYWQ"
  end

  test "413 over the cap, 502 when PostHog is unreachable" do
    with_posthog do
      post "/relay/e/", params: "x" * (Relay::MAX_BODY + 1), headers: { "Content-Type" => "text/plain" }
      assert_response :content_too_large

      Relay.http = ->(*) { raise Relay::Unavailable, "Net::OpenTimeout" }
      post "/relay/e/", params: "{}", headers: { "Content-Type" => "application/json" }
      assert_response :bad_gateway
    end
  end

  test "relays remote config for this app's project key only" do
    with_posthog do
      get "/relay/array/phc_someone_else/config.js"
      assert_response :not_found
      get "/relay/array/phc_someone_else"
      assert_response :not_found
      assert_empty @calls

      get "/relay/array/phc_test/config.js"
      assert_response :success
    end
  end

  # PostHog's edge collapses "//" and resolves dot segments (also encoded):
  # a path it would read differently from the checks here is never relayed.
  test "relays only plain paths, so the checks and PostHog read the same path" do
    with_posthog do
      [ "/relay/array//phc_someone_else/config.js", "/relay//array/phc_someone_else/config.js",
        "/relay/array/phc_test//config.js", "/relay/array/phc_test/%2e%2e/phc_someone_else/config.js",
        "/relay/array/phc_test/..%2Fphc_someone_else/config.js", "/relay/static/%2e%2e/array/phc_someone_else/config.js",
        "/relay/static/..%2Farray/phc_someone_else/config.js", "/relay/static/.hidden/x.js",
        "/relay/static/a;b/x.js", "/relay/static/x%5Cy.js", "/relay/array/phc_test%00/config.js" ].each do |path|
        get path
        assert_response :not_found, path
      end
      assert_empty @calls

      [ "/relay/e/", "/relay/i/v0/e/", "/relay/flags/", "/relay/array/phc_test/config.js", "/relay/static/chunk-AbC_123.js" ].each do |path|
        get path
        assert_response :success, path
      end
    end
  end

  test "outside PostHog's static files, nothing comes back as a script or a page" do
    script = Relay::Response.new(status: 200, headers: { "Content-Type" => "application/javascript" }, body: "alert(1)")
    with_posthog do
      Relay.http = ->(*) { script }
      get "/relay/site_app/1/token/hash/"
      assert_equal "text/plain; charset=utf-8", response.headers["Content-Type"]
      assert_equal "nosniff", response.headers["X-Content-Type-Options"]

      Relay.http = ->(*) { script.with(headers: { "Content-Type" => "text/html; charset=utf-8" }) }
      get "/relay/api/anything"
      assert_equal "text/plain; charset=utf-8", response.headers["Content-Type"]

      Relay.http = ->(*) { script }
      get "/relay/static/surveys.js"
      assert_equal "application/javascript", response.media_type
      get "/relay/array/phc_test/config.js"
      assert_equal "application/javascript", response.media_type
    end
  end

  test "with a proxy configured, only CSP reports are relayed, still scrubbed" do
    with_config(posthog_api_key: "phc_test", posthog_proxy_host: "https://e.example.com") do
      [ "/relay/e/", "/relay/flags/", "/relay/array/phc_test/config", "/relay/static/surveys.js", "/relay/report/x" ].each do |path|
        get path
        assert_response :not_found, path
      end
      assert_empty @calls

      report = { "csp-report" => { "document-uri" => "https://app.example.com/passwords/AbCdEfGhIjKlMnOpQrStUvWx/edit" } }
      post "/relay/report/?token=phc_test", params: report.to_json, headers: { "Content-Type" => "application/csp-report" }
      assert_response :success
    end

    assert_equal "https://app.example.com/passwords/:token/edit", JSON.parse(@calls.sole[:body])["csp-report"]["document-uri"]
  end

  test "429 past the limit for one address, without reaching PostHog; others still pass" do
    with_counting_cache do
      with_posthog do
        limit = RailsPlatform::AnalyticsRelayController::RATE_LIMIT
        limit.times { post "/relay/e/", params: "{}", headers: { "REMOTE_ADDR" => "203.0.113.7" } }
        assert_response :success

        post "/relay/flags/", params: "{}", headers: { "REMOTE_ADDR" => "203.0.113.7" }
        assert_response :too_many_requests
        assert_equal limit, @calls.size

        post "/relay/e/", params: "{}", headers: { "REMOTE_ADDR" => "203.0.113.8" }
        assert_response :success
      end
    end
  end

  test "a burst of CSP reports is limited on its own, and doesn't use up the events' limit" do
    with_counting_cache do
      with_posthog do
        RailsPlatform::AnalyticsRelayController::RATE_LIMIT.times { post "/relay/report/?token=phc_test", params: "{}" }
        assert_response :success
        post "/relay/report/?token=phc_test", params: "{}"
        assert_response :too_many_requests

        post "/relay/e/", params: "{}"
        assert_response :success
      end
    end
  end

  test "the relay sits outside the locale scope" do
    with_posthog { get "/relay/array/phc_test/config" }
    assert_equal "https://eu-assets.i.posthog.com/array/phc_test/config", @calls.sole[:uri].to_s
  end

  private
    # The test cache is a null store, which counts nothing, and rate_limit
    # holds on to it from class load: lend it a counter for the block.
    def with_counting_cache
      counter = ActiveSupport::Cache::MemoryStore.new
      Rails.cache.define_singleton_method(:increment) { |*args, **options| counter.increment(*args, **options) }
      yield
    ensure
      Rails.cache.singleton_class.remove_method(:increment)
    end
end
