require "test_helper"

class PasswordsControllerTest < ActionDispatch::IntegrationTest
  test "emails a reset link to an existing account" do
    assert_enqueued_email_with RailsPlatform::PasswordsMailer, :reset, args: [ users(:one), "en" ] do
      post passwords_path, params: { email_address: "one@example.com" }
    end
    assert_redirected_to new_session_path
  end

  test "answers the same for an unknown address" do
    assert_no_enqueued_emails do
      post passwords_path, params: { email_address: "nobody@example.com" }
    end
    assert_redirected_to new_session_path
    assert_equal I18n.t("rails_platform.passwords.create.sent"), flash[:notice]
  end

  test "a reset changes the password, confirms the address and removes every way back in" do
    user = users(:unconfirmed)
    user.sessions.create!
    user.passkeys.create!(external_id: "old", public_key: "key", name: "Old")
    token = user.password_reset_token

    get edit_password_path(token: token)
    assert_response :success

    put password_path(token: token), params: { password: "a brand new password", password_confirmation: "a brand new password" }

    assert_redirected_to new_session_path
    assert_equal I18n.t("rails_platform.passwords.update.passkeys_removed"), flash[:notice]
    user.reload
    assert user.authenticate("a brand new password")
    assert user.email_confirmed?
    assert_empty user.sessions
    assert_empty user.passkeys
  end

  test "a blank password changes nothing" do
    token = users(:one).password_reset_token
    put password_path(token: token), params: { password: "", password_confirmation: "" }

    assert_redirected_to edit_password_path(token: token)
    assert users(:one).reload.authenticate(PASSWORD)
  end

  test "a password that isn't a string changes nothing either" do
    user = users(:one)
    session_record = user.sessions.create!
    token = user.password_reset_token

    put password_path(token:), params: { password: [ "an array of passwords" ], password_confirmation: [ "an array of passwords" ] }

    assert_redirected_to edit_password_path(token:)
    assert user.reload.authenticate(PASSWORD)
    assert RailsPlatform::Session.exists?(session_record.id), "nothing is signed out by a reset that didn't happen"
  end

  test "a bad token goes back to the request form" do
    get edit_password_path(token: "forged")
    assert_redirected_to new_password_path
  end
end
