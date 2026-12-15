require "test_helper"

class SessionTest < ActiveSupport::TestCase
  setup { @session = users(:one).sessions.create! }

  test "active until the idle timeout or the max age" do
    assert_includes RailsPlatform::Session.active, @session

    travel RailsPlatform.config.session_idle_timeout + 1.minute
    assert @session.expired?
    assert_includes RailsPlatform::Session.expired, @session
  end

  test "each use pushes the idle timeout forward, at most once per touch interval" do
    travel 2.hours
    @session.used!
    assert_in_delta Time.current, @session.updated_at, 1.second

    assert_no_changes -> { @session.reload.updated_at } do
      travel 10.minutes
      @session.used!
    end
  end

  test "max age ends it even when used" do
    travel RailsPlatform.config.session_max_age - 1.day
    @session.used!
    travel 2.days
    assert @session.expired?
  end

  test "from_cookies finds the active session a signed cookie points to" do
    jar = ActionDispatch::Request.new(Rails.application.env_config.dup).cookie_jar
    assert_nil RailsPlatform::Session.from_cookies(jar)

    jar.signed[RailsPlatform.config.session_cookie] = @session.id
    assert_equal @session, RailsPlatform::Session.from_cookies(jar)

    travel RailsPlatform.config.session_idle_timeout + 1.minute
    assert_nil RailsPlatform::Session.from_cookies(jar)
  end
end
