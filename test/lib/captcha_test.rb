require "test_helper"

class CaptchaTest < ActiveSupport::TestCase
  Turnstile = RailsPlatform::Captcha::Turnstile

  test "off unless the flag is on and both keys are set" do
    assert_not RailsPlatform::Captcha.enabled?
    with_config(captcha: true) { assert_not RailsPlatform::Captcha.enabled?, "no keys" }
    with_config(turnstile_site_key: "site", turnstile_secret_key: "secret") do
      assert_not RailsPlatform::Captcha.enabled?, "flag off"
      assert_equal [ Turnstile::ORIGIN ], RailsPlatform::Captcha.browser_origins
      with_config(captcha: -> { true }) { assert RailsPlatform::Captcha.enabled? }
    end
  end

  test "while off, every token passes" do
    assert RailsPlatform::Captcha.client.verify(nil)
  end

  test "sends only the secret and the token, and trusts Cloudflare's answer" do
    sent = nil
    turnstile = Turnstile.new(secret_key: "secret", http: ->(url, form) { sent = [ url, form ]; [ 200, { success: false }.to_json ] })

    assert_not turnstile.verify("token")
    assert_equal [ Turnstile::VERIFY_URL, { "secret" => "secret", "response" => "token" } ], sent

    passing = Turnstile.new(secret_key: "secret", http: ->(*) { [ 200, { success: true }.to_json ] })
    assert passing.verify("token")
  end

  test "a missing token fails without calling Cloudflare" do
    turnstile = Turnstile.new(secret_key: "secret", http: ->(*) { flunk "no call expected" })
    assert_not turnstile.verify("")
  end

  test "an unreachable or broken Cloudflare lets the request through" do
    assert Turnstile.new(secret_key: "s", http: ->(*) { raise Turnstile::Unavailable, "timeout" }).verify("token")
    assert Turnstile.new(secret_key: "s", http: ->(*) { [ 503, "" ] }).verify("token")
    assert Turnstile.new(secret_key: "s", http: ->(*) { [ 200, "not json" ] }).verify("token")
  end
end
