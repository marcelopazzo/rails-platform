# Configure Rails Environment
ENV["RAILS_ENV"] = "test"

require_relative "../test/dummy/config/environment"
ActiveRecord::Migrator.migrations_paths = [ File.expand_path("../test/dummy/db/migrate", __dir__) ]
ActiveRecord::Migrator.migrations_paths << File.expand_path("../db/migrate", __dir__)
require "rails/test_help"
require "webauthn/fake_client"

ActiveSupport::TestCase.fixture_paths = [ File.expand_path("fixtures", __dir__) ]
ActionDispatch::IntegrationTest.fixture_paths = ActiveSupport::TestCase.fixture_paths
ActiveSupport::TestCase.set_fixture_class rails_platform_invitations: RailsPlatform::Invitation
ActiveSupport::TestCase.fixtures :all

module RailsPlatformTestHelpers
  PASSWORD = "correct horse battery"

  # Runs the block with some config switches changed, then restores them.
  def with_config(**changes)
    previous = changes.keys.index_with { |key| RailsPlatform.config.public_send(key) }
    changes.each { |key, value| RailsPlatform.config.public_send("#{key}=", value) }
    yield
  ensure
    previous&.each { |key, value| RailsPlatform.config.public_send("#{key}=", value) }
  end
end

# Records analytics events instead of sending them.
class FakeAnalyticsClient
  attr_reader :events

  def initialize = @events = []
  def capture(user, event, properties) = @events << [ user, event, properties ]
  def feature_enabled?(flag, _user) = flag == "beta"
end

class ActiveSupport::TestCase
  include RailsPlatformTestHelpers
  include ActionMailer::TestHelper
  include ActiveJob::TestHelper
end

class ActionDispatch::IntegrationTest
  def sign_in_as(user, password: PASSWORD)
    post session_path, params: { email_address: user.email_address, password: }
    assert cookies[:session_id].present?, "expected to be signed in"
  end

  def sign_out
    delete session_path
  end
end
