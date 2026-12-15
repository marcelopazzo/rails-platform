require "test_helper"

class AuthenticationTest < ActionDispatch::IntegrationTest
  test "protected pages send visitors to sign in, then back where they were going" do
    get root_path(q: "x")
    assert_redirected_to new_session_path

    sign_in_as users(:one)
    assert_redirected_to root_url(q: "x")
    follow_redirect!
    assert_equal "Hello one@example.com", response.body
  end

  test "public pages stay open and still know who is signed in" do
    get about_path
    assert_equal "about", response.body

    sign_in_as users(:one)
    get about_path
    assert_equal "about (signed in)", response.body
  end

  test "an expired session no longer signs in" do
    sign_in_as users(:one)
    travel RailsPlatform.config.session_idle_timeout + 1.day

    get root_path
    assert_redirected_to new_session_path
  end

  test "after_sign_in_url decides where sign-in lands when no page asked" do
    with_config(after_sign_in_url: -> { about_url }) do
      sign_in_as users(:one)
      assert_redirected_to about_url
    end
  end
end
