require "test_helper"

class PasskeyOfferTest < ActionDispatch::IntegrationTest
  ORIGIN = "http://www.example.com"

  setup do
    @user = users(:one)
    @authenticator = WebAuthn::FakeClient.new(ORIGIN)
  end

  test "a password sign-in without a passkey stops at the offer, then goes where it was going" do
    with_config(passkey_offer: true) do
      get root_path(q: "x")
      sign_in_as @user
      assert_redirected_to offer_passkeys_path

      follow_redirect!
      assert_response :success
      assert_select "a[href=?]", root_path(q: "x")
      assert_select "[data-rails-platform--passkey-unsupported-url-value=?]", root_path(q: "x")
    end
  end

  test "adding the passkey on the offer continues where the sign-in was going" do
    with_config(passkey_offer: true) do
      get root_path(q: "x")
      sign_in_as @user
      follow_redirect!

      register_passkey(referer: "#{ORIGIN}#{offer_passkeys_path}")

      assert_response :success
      assert_equal root_path(q: "x"), response.parsed_body["redirect_url"]
      assert_equal 1, @user.passkeys.count
    end
  end

  test "declining for good skips the offer on this browser" do
    with_config(passkey_offer: true) do
      sign_in_as @user
      post decline_offer_passkeys_path
      assert_redirected_to root_url

      delete session_path
      sign_in_as @user
      assert_redirected_to root_url
    end
  end

  test "no offer for someone who already has a passkey" do
    with_config(passkey_offer: true) do
      sign_in_as @user
      register_passkey
      delete session_path

      sign_in_as @user
      assert_redirected_to root_url

      get offer_passkeys_path
      assert_redirected_to root_url
    end
  end

  test "no offer when it or passkeys are off" do
    with_config(passkey_offer: false) do
      sign_in_as @user
      assert_redirected_to root_url
    end
    delete session_path

    with_config(passkey_offer: true, passkeys: false) do
      sign_in_as @user
      assert_redirected_to root_url
    end
  end

  test "the offer needs a signed-in user" do
    get offer_passkeys_path
    assert_redirected_to new_session_path
  end

  private
    def register_passkey(referer: nil)
      post options_passkeys_path, as: :json
      credential = @authenticator.create(challenge: response.parsed_body["challenge"], rp_id: "www.example.com", user_verified: true)
      post passkeys_path, params: { credential:, name: "" }, headers: { "Referer" => referer }.compact, as: :json
    end
end
