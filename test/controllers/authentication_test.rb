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

  test "only page navigations are remembered for after sign-in" do
    get root_path(q: "frame"), headers: { "Turbo-Frame" => "panel" }
    get root_path(q: "fetch"), xhr: true
    get root_path(q: "json"), as: :json
    get root_path(q: "prefetch"), headers: { "Sec-Purpose" => "prefetch" }
    get root_path(q: "x" * 2_100)

    sign_in_as users(:one)
    assert_redirected_to root_url
  end

  test "a form submitted after the session ended returns to its page after sign-in" do
    delete other_sessions_path, headers: { "Referer" => "http://www.example.com/about?tab=security" }
    assert_redirected_to new_session_path

    sign_in_as users(:one)
    assert_redirected_to "http://www.example.com/about?tab=security"
  end

  test "a form submitted from another site is not returned to" do
    delete other_sessions_path, headers: { "Referer" => "https://elsewhere.example/about" }

    sign_in_as users(:one)
    assert_redirected_to root_url
  end

  test "a referer whose path reads as another host is not returned to" do
    delete other_sessions_path, headers: { "Referer" => "http://www.example.com//elsewhere.example/about" }

    sign_in_as users(:one)
    assert_redirected_to root_url
  end

  test "a page whose path reads as another host is not returned to" do
    get "//elsewhere.example/about"

    sign_in_as users(:one)
    assert_redirected_to root_url
  end

  test "the return path stays on this site whatever host the request named" do
    get root_path(q: "x"), headers: { "Host" => "elsewhere.example" }
    host! "www.example.com"

    sign_in_as users(:one)
    assert_redirected_to "http://www.example.com/?q=x"
  end
end
