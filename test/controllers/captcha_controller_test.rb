require "test_helper"

class CaptchaControllerTest < ActionDispatch::IntegrationTest
  # Accepts only the token "good".
  FakeTurnstile = Struct.new(:calls) do
    def verify(token) = (calls << token) && token == "good"
  end

  setup { @turnstile = FakeTurnstile.new([]) }
  teardown { RailsPlatform::Captcha.client = nil }

  def with_turnstile(&)
    RailsPlatform::Captcha.client = @turnstile
    with_config(captcha: true, turnstile_site_key: "site-key", turnstile_secret_key: "secret", &)
  end

  test "the public forms show the widget while it is on" do
    with_turnstile do
      [ new_session_path, new_registration_path, new_password_path ].each do |path|
        get path
        assert_select "[data-controller='rails-platform--captcha'][data-rails-platform--captcha-site-key-value='site-key']", 1, path
      end
    end

    get new_session_path
    assert_select "[data-controller='rails-platform--captcha']", 0
  end

  test "sign-in needs a good token" do
    with_turnstile do
      post session_path, params: { email_address: "one@example.com", password: PASSWORD, "cf-turnstile-response" => "bad" }
      assert_equal I18n.t("rails_platform.captcha.failed"), flash[:alert]
      assert cookies[:session_id].blank?

      post session_path, params: { email_address: "one@example.com", password: PASSWORD, "cf-turnstile-response" => "good" }
      assert cookies[:session_id].present?
    end
    assert_equal %w[bad good], @turnstile.calls
  end

  test "sign-up and password reset check it too" do
    with_turnstile do
      assert_no_difference -> { User.count } do
        post registration_path, params: { user: { email_address: "bot@example.com", password: PASSWORD, password_confirmation: PASSWORD } }
      end
      assert_response :unprocessable_content

      assert_no_enqueued_emails do
        post passwords_path, params: { email_address: "one@example.com" }
      end
      assert_redirected_to new_password_path(email_address: "one@example.com")
    end
  end

  test "a custom verifier replaces Turnstile" do
    with_turnstile do
      with_config(captcha_verifier: -> { true }) do
        post session_path, params: { email_address: "one@example.com", password: PASSWORD }
        assert cookies[:session_id].present?
      end
    end
    assert_empty @turnstile.calls
  end

  test "the token is filtered from the logs" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal "[FILTERED]", filter.filter("cf-turnstile-response" => "token")["cf-turnstile-response"]
  end
end
