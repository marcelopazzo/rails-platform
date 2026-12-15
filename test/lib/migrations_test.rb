require "test_helper"

# The install migrations only add what's missing, so an app with its own
# tables and columns can run them; rolling back must not take those away.
class MigrationsTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  MIGRATIONS = Dir[RailsPlatform::Engine.root.join("db/migrate/*.rb")].sort

  test "rolling back leaves every table and column, rows and all" do
    session = users(:one).sessions.create!
    columns = User.connection.columns(:users).map(&:name)

    MIGRATIONS.reverse_each { |file| migration_from(file).migrate(:down) }

    assert RailsPlatform::Session.exists?(session.id)
    assert_equal columns, User.connection.columns(:users).map(&:name)
  ensure
    session&.destroy
  end

  test "running them again on a database that has everything changes nothing" do
    tables = User.connection.tables.sort

    assert_nothing_raised { MIGRATIONS.each { |file| migration_from(file).migrate(:up) } }
    assert_equal tables, User.connection.tables.sort
  end

  private
    def migration_from(file)
      load file
      File.basename(file, ".rb").sub(/\A\d+_/, "").camelize.constantize.new.tap { |migration| migration.verbose = false }
    end
end
