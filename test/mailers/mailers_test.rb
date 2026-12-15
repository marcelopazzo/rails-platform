require "test_helper"

class MailersTest < ActionMailer::TestCase
  test "password reset links to the edit page with a working token" do
    user = users(:one)
    mail = RailsPlatform::PasswordsMailer.reset(user, "en")

    assert_equal [ "one@example.com" ], mail.to
    token = mail.text_part.body.to_s[%r{/passwords/([^/\s]+)/edit}, 1]
    assert_equal user, User.find_by_password_reset_token(token)
  end

  test "confirmation links carry a confirmation token, in the account's language" do
    user = users(:unconfirmed)
    mail = RailsPlatform::EmailConfirmationsMailer.confirm(user, "pt-BR")

    assert_equal "Confirme seu email", mail.subject
    token = mail.text_part.body.to_s[%r{/pt-BR/email_confirmations/(\S+)}, 1]
    assert_equal user, User.find_by_token_for(:email_confirmation, token)
  end

  test "already-registered note links to sign-in and reset" do
    mail = RailsPlatform::EmailConfirmationsMailer.already_registered(users(:one), "en")

    assert_includes mail.text_part.body.to_s, "http://www.example.com/session/new"
    assert_includes mail.text_part.body.to_s, "http://www.example.com/passwords/new"
  end

  test "invitation links to the invitation page" do
    invitation = RailsPlatform::Invitation.link!
    invitation.update!(email: "friend@example.com")
    mail = RailsPlatform::InvitationsMailer.invite(invitation)

    assert_equal [ "friend@example.com" ], mail.to
    assert_includes mail.html_part.body.to_s, "/invitations/#{invitation.token}"
  end
end
