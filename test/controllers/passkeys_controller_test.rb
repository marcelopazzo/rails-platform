require "test_helper"

class PasskeysControllerTest < ActionDispatch::IntegrationTest
  ORIGIN = "http://www.example.com"

  setup do
    @user = users(:one)
    @authenticator = WebAuthn::FakeClient.new(ORIGIN)
  end

  test "adds a passkey and signs in with it, without an email" do
    sign_in_as @user
    register_passkey(name: "iPhone")

    assert_response :success
    passkey = @user.passkeys.sole
    assert_equal "iPhone", passkey.name

    sign_out
    post session_passkey_options_path, as: :json
    challenge = response.parsed_body["challenge"]
    assert_empty Array(response.parsed_body["allowCredentials"]), "discoverable: no email needed"

    post session_passkey_path, params: { credential: @authenticator.get(challenge:, rp_id: "www.example.com", user_verified: true) }, as: :json

    assert_response :success
    assert_equal root_url, response.parsed_body["redirect_url"]
    assert cookies[:session_id].present?
    assert passkey.reload.last_used_at
  end

  test "rejects an assertion for a different challenge" do
    sign_in_as @user
    register_passkey
    sign_out

    post session_passkey_options_path, as: :json
    post session_passkey_path, params: { credential: @authenticator.get(challenge: WebAuthn.generate_user_id, rp_id: "www.example.com", user_verified: true) }, as: :json

    assert_response :unprocessable_content
    assert_equal I18n.t("rails_platform.passkeys.failed"), response.parsed_body["error"]
  end

  # A passkey is the only factor at sign-in: touching the device isn't enough.
  test "a passkey that didn't verify its user neither registers nor signs in" do
    sign_in_as @user
    post options_passkeys_path, as: :json
    assert_equal "required", response.parsed_body.dig("authenticatorSelection", "userVerification")
    unverified = @authenticator.create(challenge: response.parsed_body["challenge"], rp_id: "www.example.com", user_verified: false)
    post passkeys_path, params: { credential: unverified }, as: :json
    assert_response :unprocessable_content
    assert_empty @user.passkeys

    register_passkey
    sign_out
    post session_passkey_options_path, as: :json
    assert_equal "required", response.parsed_body["userVerification"]
    challenge = response.parsed_body["challenge"]
    post session_passkey_path, params: { credential: @authenticator.get(challenge:, rp_id: "www.example.com", user_verified: false) }, as: :json

    assert_response :unprocessable_content
    assert cookies[:session_id].blank?
  end

  # These endpoints take JSON from anyone: garbage is refused, never a 500.
  test "a malformed credential is refused like a bad signature" do
    @user.passkeys.create!(external_id: "known", public_key: "key", name: "Known")
    not_json = Base64.urlsafe_encode64("not json", padding: false)
    garbage = [
      "a string", [ 1 ], { id: "known" }, { id: [ "known" ] },
      { id: "known", rawId: "known", type: "public-key", response: { clientDataJSON: "!!", authenticatorData: "!!", signature: "!!" } },
      { id: "known", rawId: "known", type: "password", response: {} },
      { id: "known", rawId: "other", type: "public-key", response: {} },
      { id: "known", rawId: "known", type: "public-key", response: { clientDataJSON: not_json, authenticatorData: not_json, attestationObject: not_json, signature: not_json } }
    ]

    garbage.each do |credential|
      post session_passkey_options_path, as: :json
      post session_passkey_path, params: { credential: }, as: :json
      assert_response :unprocessable_content, "sign-in with #{credential.inspect}"
    end
    post session_passkey_options_path, as: :json
    post session_passkey_path, params: {}, as: :json
    assert_response :unprocessable_content
    assert cookies[:session_id].blank?

    sign_in_as users(:two)
    (garbage + [ { id: "x", rawId: "x", type: "public-key", response: { clientDataJSON: "!!", attestationObject: "!!" } } ]).each do |credential|
      post options_passkeys_path, as: :json
      post passkeys_path, params: { credential: }, as: :json
      assert_response :unprocessable_content, "registration with #{credential.inspect}"
    end
    assert_empty users(:two).passkeys
  end

  test "registration needs an account and a fresh challenge" do
    post options_passkeys_path, as: :json
    assert_redirected_to new_session_path

    sign_in_as @user
    post passkeys_path, params: { credential: @authenticator.create(challenge: "never-issued", rp_id: "www.example.com", user_verified: true) }, as: :json
    assert_response :unprocessable_content
  end

  test "adding a passkey returns to the page it was added from, on this site only" do
    sign_in_as @user

    register_passkey(referer: "http://www.example.com/account?tab=security")
    assert_equal "http://www.example.com/account?tab=security", response.parsed_body["redirect_url"]

    @user.passkeys.destroy_all
    register_passkey(referer: "https://evil.example/account")
    assert_equal root_url, response.parsed_body["redirect_url"]

    # A URL with this site's host but a scheme the browser would run.
    @user.passkeys.destroy_all
    register_passkey(referer: "javascript://www.example.com/%0Aalert(1)")
    assert_equal root_url, response.parsed_body["redirect_url"]
  end

  test "removes only the user's own passkeys" do
    sign_in_as @user
    register_passkey
    other = users(:two).passkeys.create!(external_id: "other", public_key: "key", name: "Other")

    delete passkey_path(id: @user.passkeys.sole)
    assert_empty @user.passkeys.reload

    delete passkey_path(id: other)
    assert_response :not_found
  end

  test "every passkey route answers 404 while passkeys are off" do
    with_config(passkeys: false) do
      post session_passkey_options_path, as: :json
      assert_response :not_found

      sign_in_as @user
      post options_passkeys_path, as: :json
      assert_response :not_found
    end
  end

  test "the manage partial lists passkeys on the host's account page" do
    sign_in_as @user
    @user.passkeys.create!(external_id: "x", public_key: "key", name: "Laptop")

    get account_path
    assert_response :success
    assert_select "li strong", "Laptop"
    assert_select "[data-rails-platform--passkey-url-value=?]", passkeys_path
  end

  private
    def register_passkey(name: "", referer: nil)
      post options_passkeys_path, as: :json
      options = response.parsed_body
      assert_equal @user.webauthn_id, options.dig("user", "id")
      credential = @authenticator.create(challenge: options["challenge"], rp_id: "www.example.com", user_verified: true)
      post passkeys_path, params: { credential:, name: }, headers: { "Referer" => referer }.compact, as: :json
    end
end
