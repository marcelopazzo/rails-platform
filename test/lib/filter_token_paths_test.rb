require "test_helper"

class FilterTokenPathsTest < ActionDispatch::IntegrationTest
  def filtered(path) = ActionDispatch::Request.new(Rack::MockRequest.env_for(path)).filtered_path

  test "reset, invitation and confirmation tokens are masked in logged paths" do
    assert_equal "/passwords/[FILTERED]/edit", filtered("/passwords/abc123--sig/edit")
    assert_equal "/en/invitations/[FILTERED]/accept", filtered("/en/invitations/vBUa1PWg/accept")
    assert_equal "/en/invitations/[FILTERED]", filtered("/en/invitations/vBUa1PWg")
    assert_equal "/email_confirmations/[FILTERED]", filtered("/email_confirmations/eyJfcmFpbHMi--abc")
    assert_equal "/account/passwords/[FILTERED]/edit?x=1", filtered("/account/passwords/abc123--sig/edit?x=1")
  end

  test "other paths and the new-password form are left alone" do
    assert_equal "/en/passwords/new", filtered("/en/passwords/new")
    assert_equal "/passwords", filtered("/passwords")
    assert_equal "/passkeys/12", filtered("/passkeys/12")
  end

  test "the Started line logs the masked path" do
    log = StringIO.new
    logger = ActiveSupport::Logger.new(log)
    Rails::Rack::Logger.new(->(_) { [ 200, {}, [] ] }).tap { |app| app.define_singleton_method(:logger) { logger } }
      .call(Rack::MockRequest.env_for("/passwords/secret-token/edit"))

    assert_includes log.string, "/passwords/[FILTERED]/edit"
    assert_not_includes log.string, "secret-token"
  end

  test "a redirect back to a reset form logs no token but keeps the real Location" do
    token = users(:one).password_reset_token
    put password_path(token:), params: { password: "short", password_confirmation: "nope" }

    assert_includes response.location, token, "the browser still gets the real URL"
    assert_not_includes response.filtered_location, token
  end

  test "passwords and the token path parameter are filtered from logged parameters" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    filtered = filter.filter("token" => "abc", "password" => "hunter2", "password_confirmation" => "hunter2")

    assert_equal %w[[FILTERED]] * 3, filtered.values
  end
end
