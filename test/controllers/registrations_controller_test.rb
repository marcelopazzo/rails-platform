require "test_helper"

class RegistrationsControllerTest < ActionDispatch::IntegrationTest
  def sign_up(email_address, password: PASSWORD)
    post registration_path, params: { user: { email_address:, password:, password_confirmation: password } }
  end

  test "creates an unconfirmed account and emails the link" do
    assert_enqueued_email_with RailsPlatform::EmailConfirmationsMailer, :confirm, args: ->(args) { args.first.email_address == "new@example.com" } do
      sign_up "new@example.com"
    end

    assert_redirected_to new_session_path
    assert_not User.find_by(email_address: "new@example.com").email_confirmed?
    assert cookies[:session_id].blank?
  end

  test "answers the same for a taken address, and tells its owner" do
    assert_enqueued_email_with RailsPlatform::EmailConfirmationsMailer, :already_registered, args: ->(args) { args.first == users(:one) } do
      sign_up "one@example.com", password: "another long password"
    end

    assert_redirected_to new_session_path
    assert users(:one).reload.authenticate(PASSWORD), "a confirmed account keeps its password"
  end

  # The session is encrypted but its size shows: remembering the browser
  # only for addresses without a confirmed account would tell them apart.
  test "the session cookie is the same size whether or not the address has an account" do
    pending_account = User.create!(email_address: "pending@example.com", password: PASSWORD)
    key = Rails.application.config.session_options[:key]

    sizes = [ users(:one).email_address, "nobody@example.com", pending_account.email_address ].map do |email_address|
      browser = open_session
      browser.post registration_path, params: { user: { email_address:, password: PASSWORD, password_confirmation: PASSWORD } }
      browser.cookies[key].length
    end

    assert_equal 1, sizes.uniq.size, "session cookie sizes differ: #{sizes.inspect}"
  end

  test "shows form errors" do
    sign_up "new@example.com", password: "short"
    assert_response :unprocessable_content
    assert_select "[role=alert] li"
  end

  test "without email confirmation it signs in at once" do
    with_config(email_confirmation: false) do
      events = []
      ActiveSupport::Notifications.subscribed(->(*, payload) { events << payload }, "sign_up.rails_platform") do
        sign_up "quick@example.com"
      end

      assert_redirected_to root_url
      assert cookies[:session_id].present?
      assert_equal "password", events.sole[:method]
    end
  end

  test "closed while invite-only, also when the flag is a callable" do
    with_config(invite_only: -> { true }) do
      get new_registration_path
      assert_redirected_to new_session_path

      assert_no_difference -> { User.count } do
        sign_up "new@example.com"
      end
    end
  end

  test "closed sign-up can send visitors elsewhere (e.g. a waitlist)" do
    with_config(registration: false, registration_closed_url: -> { about_url }) do
      get new_registration_path
      assert_redirected_to about_url
    end
  end
end
