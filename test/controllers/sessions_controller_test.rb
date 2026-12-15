require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  test "sign-in page" do
    get new_session_path
    assert_response :success
    assert_select "form[action=?]", session_path
    assert_select "[data-controller='rails-platform--passkey']"
    assert_select "a[href=?]", new_registration_path
  end

  test "the page hides passkeys and sign-up when they are off" do
    with_config(passkeys: false, invite_only: true) do
      get new_session_path
      assert_select "[data-controller='rails-platform--passkey']", count: 0
      assert_select "a[href=?]", new_registration_path, count: 0
    end
  end

  test "signs in with the right password and announces it" do
    events = []
    callback = ->(*, payload) { events << payload }
    ActiveSupport::Notifications.subscribed(callback, "sign_in.rails_platform") do
      post session_path, params: { email_address: "ONE@example.com", password: PASSWORD }
    end

    assert_redirected_to root_url
    assert cookies[:session_id].present?
    assert_equal [ { user: users(:one), method: "password" } ], events
  end

  test "the session cookie is HttpOnly, SameSite=Lax, and Secure over HTTPS" do
    https!
    post session_path, params: { email_address: users(:one).email_address, password: PASSWORD }
    cookie = Array(response.headers["Set-Cookie"]).join("\n").lines.find { |line| line.start_with?("session_id=") }

    assert_match(/; secure/i, cookie)
    assert_match(/; httponly/i, cookie)
    assert_match(/; samesite=lax/i, cookie)

    # Plain HTTP (development) still gets its cookie, without the flag.
    https!(false)
    reset!
    post session_path, params: { email_address: users(:one).email_address, password: PASSWORD }
    cookie = Array(response.headers["Set-Cookie"]).join("\n").lines.find { |line| line.start_with?("session_id=") }
    assert cookie
    assert_no_match(/; secure/i, cookie)
  end

  test "refuses a wrong password, keeping the address typed" do
    post session_path, params: { email_address: "one@example.com", password: "wrong password" }

    assert_redirected_to new_session_path(email_address: "one@example.com")
    assert_equal I18n.t("rails_platform.sessions.create.invalid"), flash[:alert]
    assert cookies[:session_id].blank?
  end

  test "an array of addresses matches nothing" do
    post session_path, params: { email_address: [ "one@example.com" ], password: PASSWORD }
    assert cookies[:session_id].blank?
  end

  test "an unconfirmed account gets a new link instead of a session" do
    assert_enqueued_emails(1) do
      post session_path, params: { email_address: "unconfirmed@example.com", password: PASSWORD }
    end
    assert_equal I18n.t("rails_platform.sessions.create.confirm_email"), flash[:alert]
    assert cookies[:session_id].blank?
  end

  test "without email confirmation, unconfirmed accounts sign in" do
    with_config(email_confirmation: false) do
      post session_path, params: { email_address: "unconfirmed@example.com", password: PASSWORD }
      assert cookies[:session_id].present?
    end
  end

  test "a failed captcha stops sign-in" do
    with_config(captcha_verifier: -> { params[:captcha] == "ok" }) do
      post session_path, params: { email_address: "one@example.com", password: PASSWORD }
      assert_equal I18n.t("rails_platform.captcha.failed"), flash[:alert]
      assert cookies[:session_id].blank?

      post session_path, params: { email_address: "one@example.com", password: PASSWORD, captcha: "ok" }
      assert cookies[:session_id].present?
    end
  end

  test "sign-out ends the session" do
    sign_in_as users(:one)
    session_record = users(:one).sessions.sole

    delete session_path
    assert_redirected_to new_session_path
    assert_not RailsPlatform::Session.exists?(session_record.id)

    get root_path
    assert_redirected_to new_session_path
  end

  test "after_sign_out_url decides where sign-out lands" do
    sign_in_as users(:one)

    with_config(after_sign_out_url: -> { about_url }) { delete session_path }

    assert_redirected_to about_url
  end

  test "signs out every other session, keeping this one" do
    other = users(:one).sessions.create!
    sign_in_as users(:one)

    delete other_sessions_path
    assert_equal I18n.t("rails_platform.sessions.destroy_others.ended", count: 1), flash[:notice]
    assert_not RailsPlatform::Session.exists?(other.id)
    assert_equal 1, users(:one).sessions.count

    get root_path
    assert_response :success
  end

  test "signing out others needs a session" do
    delete other_sessions_path
    assert_redirected_to new_session_path
  end

  test "pages follow the locale scope" do
    get new_session_path(locale: "pt-BR")
    assert_select "h1", "Entrar"
  end
end
