require "test_helper"

class EmailConfirmationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:unconfirmed)
    @token = @user.generate_token_for(:email_confirmation)
  end

  test "another browser confirms with the account's password" do
    get email_confirmation_path(token: @token)
    assert_response :success
    assert_not @user.reload.email_confirmed?

    patch email_confirmation_path(token: @token), params: { password: "wrong password" }
    assert_response :unprocessable_content

    patch email_confirmation_path(token: @token), params: { password: PASSWORD }
    assert_redirected_to root_url
    assert @user.reload.email_confirmed?
    assert cookies[:session_id].present?
  end

  test "the browser that signed up confirms at once" do
    post registration_path, params: { user: { email_address: "fresh@example.com", password: PASSWORD, password_confirmation: PASSWORD } }
    user = User.find_by!(email_address: "fresh@example.com")

    get email_confirmation_path(token: user.generate_token_for(:email_confirmation))
    assert_redirected_to root_url
    assert user.reload.email_confirmed?
  end

  test "a spent or forged link is refused" do
    @user.confirm_email!

    get email_confirmation_path(token: @token)
    assert_redirected_to new_session_path
    get email_confirmation_path(token: "forged")
    assert_redirected_to new_session_path
  end
end
