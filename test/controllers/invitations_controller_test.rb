require "test_helper"

class InvitationsControllerTest < ActionDispatch::IntegrationTest
  def accept(invitation, email_address)
    post accept_invitation_path(token: invitation.token), params: { user: { email_address:, password: PASSWORD, password_confirmation: PASSWORD } }
  end

  test "an email invitation fills in its address and signs in at once" do
    invitation = RailsPlatform::Invitation.email!(email: "friend@example.com")

    get invitation_path(token: invitation.token)
    assert_response :success
    assert_select "input[name='user[email_address]'][value=?]", "friend@example.com"

    with_config(invite_only: true) { accept invitation, "friend@example.com" }

    assert_redirected_to root_url
    assert cookies[:session_id].present?
    assert_equal invitation, User.find_by!(email_address: "friend@example.com").invitation
  end

  test "after_sign_up_url sends new accounts somewhere else than sign-in does" do
    invitation = RailsPlatform::Invitation.email!(email: "friend@example.com")
    get root_path

    with_config(after_sign_up_url: -> { about_url }, after_sign_in_url: -> { root_url }) do
      accept invitation, "friend@example.com"
    end

    assert_redirected_to about_url
  end

  test "with another address the account confirms its email first" do
    invitation = RailsPlatform::Invitation.link!(max_uses: 5)

    assert_enqueued_emails(1) { accept invitation, "someone@example.com" }
    assert_redirected_to new_session_path
    assert cookies[:session_id].blank?
  end

  test "form errors keep the invitation" do
    invitation = RailsPlatform::Invitation.link!
    accept invitation, "not-an-email"

    assert_response :unprocessable_content
    assert_equal 0, invitation.reload.uses_count
  end

  test "spent, revoked or unknown invitations are refused" do
    invitation = RailsPlatform::Invitation.link!
    invitation.revoke!

    get invitation_path(token: invitation.token)
    assert_redirected_to new_session_path
    assert_equal I18n.t("rails_platform.invitations.unusable"), flash[:alert]

    get invitation_path(token: "unknown")
    assert_redirected_to new_session_path
  end

  test "a refused invitation goes where closed sign-up goes, but only while sign-up is closed" do
    with_config(registration_closed_url: -> { about_url }) do
      with_config(invite_only: true) do
        get invitation_path(token: "unknown")
        assert_redirected_to about_url
        assert_equal I18n.t("rails_platform.invitations.unusable"), flash[:alert]

        I18n.backend.store_translations(:en, rails_platform: { invitations: { unusable_closed: "Join the waitlist." } })
        get invitation_path(token: "unknown")
        assert_equal "Join the waitlist.", flash[:alert], "the app's own text while sign-up is closed"
      ensure
        I18n.backend.reload!
      end

      with_config(invite_only: false, registration: true) do
        get invitation_path(token: "unknown")
        assert_redirected_to new_session_path
      end
    end
  end

  test "answers 404 while invitations are off" do
    with_config(invitations: false) do
      get invitation_path(token: RailsPlatform::Invitation.link!.token)
      assert_response :not_found
    end
  end
end
