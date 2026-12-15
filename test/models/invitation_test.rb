require "test_helper"

class InvitationTest < ActiveSupport::TestCase
  test "email invitations are mailed, single use and expire after the TTL" do
    invitation = nil
    assert_enqueued_emails(1) { invitation = RailsPlatform::Invitation.email!(email: " Friend@Example.com ", locale: "pt-BR") }

    assert_equal "friend@example.com", invitation.email
    assert_equal 1, invitation.max_uses
    assert_equal "pt-BR", invitation.locale
    assert_in_delta RailsPlatform::Invitation::TTL.from_now, invitation.expires_at, 1.minute
  end

  test "email invitations need an address" do
    assert_raises(ActiveRecord::RecordInvalid) { RailsPlatform::Invitation.email!(email: " ") }
  end

  test "links take their own validity and use count" do
    invitation = RailsPlatform::Invitation.link!(max_uses: 3, valid_days: 30)

    assert_nil invitation.email
    assert_in_delta 30.days.from_now, invitation.expires_at, 1.minute
    assert_not RailsPlatform::Invitation.new(max_uses: 2, email: "a@example.com").valid?
  end

  test "states" do
    invitation = RailsPlatform::Invitation.link!(max_uses: 1)
    assert_equal :active, invitation.state

    invitation.update!(uses_count: 1)
    assert_equal :used_up, invitation.state

    invitation.update!(uses_count: 0, expires_at: 1.minute.ago)
    assert_equal :expired, invitation.state
    assert_not_includes RailsPlatform::Invitation.usable, invitation

    invitation.revoke!
    assert_equal :revoked, invitation.state
  end

  test "redeeming an email invitation with its address confirms the account" do
    invitation = RailsPlatform::Invitation.email!(email: "friend@example.com")
    user = invitation.redeem(email_address: "FRIEND@example.com", password: PASSWORD, password_confirmation: PASSWORD)

    assert user.persisted?
    assert user.email_confirmed?
    assert_equal invitation, user.invitation
    assert_equal :used_up, invitation.reload.state
  end

  test "redeeming with another address leaves it unconfirmed, and a failed sign-up spends nothing" do
    invitation = RailsPlatform::Invitation.link!(max_uses: 2)

    invalid = invitation.redeem(email_address: "not-an-email", password: PASSWORD)
    assert_not invalid.persisted?
    assert_equal 0, invitation.reload.uses_count

    user = invitation.redeem(email_address: "other@example.com", password: PASSWORD)
    assert_not user.email_confirmed?
    assert_equal 1, invitation.reload.uses_count
  end

  test "a used-up invitation redeems nothing" do
    invitation = RailsPlatform::Invitation.link!(max_uses: 1)
    invitation.update!(uses_count: 1)

    assert_nil invitation.redeem(email_address: "late@example.com", password: PASSWORD)
  end
end
