require "test_helper"

class AuthenticatableTest < ActiveSupport::TestCase
  test "normalizes the address and generates a webauthn id" do
    user = User.create!(email_address: "  New@Example.COM ", password: PASSWORD)

    assert_equal "new@example.com", user.email_address
    assert user.webauthn_id.present?
  end

  test "enforces the configured minimum password length" do
    user = User.new(email_address: "short@example.com", password: "short")
    assert_not user.valid?
    assert user.errors.of_kind?(:password, :too_short)

    with_config(min_password_length: 4) { assert User.new(email_address: "short@example.com", password: "short").valid? }
  end

  test "throttle key is the same for every spelling of an address, and nil for blank" do
    assert_equal User.throttle_key("one@example.com"), User.throttle_key(" ONE@example.com")
    assert_nil User.throttle_key(" ")
  end

  test "sends a confirmation to unconfirmed accounts, and not again within the resend window" do
    user = users(:unconfirmed)

    assert_enqueued_emails(1) { assert user.send_email_confirmation! }
    assert_no_enqueued_emails { assert_not user.send_email_confirmation! }
  end

  test "a confirmed account gets the already-registered note instead" do
    assert_enqueued_email_with RailsPlatform::EmailConfirmationsMailer, :already_registered, args: [ users(:one), "en" ] do
      users(:one).send_email_confirmation!("en")
    end
  end

  test "the confirmation token is spent once the address is confirmed" do
    user = users(:unconfirmed)
    token = user.generate_token_for(:email_confirmation)
    assert_equal user, User.find_by_token_for(:email_confirmation, token)

    user.confirm_email!
    assert_nil User.find_by_token_for(:email_confirmation, token)
  end
end
