# Skips a table the app already has (its own, renamed, rows and all).
class CreateRailsPlatformSessions < ActiveRecord::Migration[8.1]
  def up
    create_table :rails_platform_sessions, if_not_exists: true do |t|
      t.bigint :user_id, null: false, index: true
      t.string :ip_address
      t.string :user_agent
      t.timestamps
    end
  end

  # Rolling back leaves the table: it may be the app's own from before
  # (renamed), and it holds accounts. Drop it by hand if it must go.
  def down
  end
end
