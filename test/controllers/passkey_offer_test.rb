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

      register_passkey(from_offer: true)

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

  test "a signed-out visit to the offer never makes it its own destination" do
    with_config(passkey_offer: true) do
      get offer_passkeys_path
      sign_in_as @user
      assert_redirected_to offer_passkeys_path

      follow_redirect!
      assert_select "a[href=?]", root_path
    end
  end

  test "the offer is never its own destination, whatever locale prefix it was visited with" do
    with_config(passkey_offer: true) do
      # Visited under /en, signed in without the prefix.
      get "/en/passkeys/offer"
      post "/session", params: { email_address: @user.email_address, password: PASSWORD }
      assert_redirected_to "/passkeys/offer"

      follow_redirect!
      assert_select "a[href=?]", "/"
      assert_select "a[href*=offer]", count: 0
    end
  end

  test "an app served under a sub-path still offers, and never as its own destination" do
    with_config(passkey_offer: true) do
      sub = { "SCRIPT_NAME" => "/app" }
      get "/en/passkeys/offer", env: sub
      post "/session", params: { email_address: @user.email_address, password: PASSWORD }, env: sub
      assert_redirected_to "/app/passkeys/offer"

      get "/passkeys/offer", env: sub
      assert_select "a[href=?]", "/app/"
      assert_select "a[href*=offer]", count: 0
    end
  end

  test "a destination kept for the offer does not outlive its session" do
    with_config(passkey_offer: true) do
      get root_path(q: "first")
      sign_in_as @user
      cookies.delete(:session_id)

      sign_in_as users(:two)
      follow_redirect!
      assert_select "a[href=?]", root_url
      assert_select "a[href*=first]", count: 0
    end
  end

  test "no offer where the host serves sign-in without the passkey pages" do
    with_routing do |set|
      set.draw do
        constraints(host: "auth.example.com") { rails_platform_routes only: :sessions }
        constraints(host: "www.example.com") do
          rails_platform_routes except: :sessions
          root "home#show"
        end
      end

      with_config(passkey_offer: true) do
        host! "auth.example.com"
        post "/session", params: { email_address: @user.email_address, password: PASSWORD }
        assert_no_match "/passkeys/offer", response.location
      end
    end
  end

  test "the offer needs a signed-in user" do
    get offer_passkeys_path
    assert_redirected_to new_session_path
  end

  private
    def register_passkey(from_offer: false)
      post options_passkeys_path, as: :json
      credential = @authenticator.create(challenge: response.parsed_body["challenge"], rp_id: "www.example.com", user_verified: true)
      post passkeys_path(from: (:offer if from_offer)), params: { credential:, name: "" }, as: :json
    end
end
