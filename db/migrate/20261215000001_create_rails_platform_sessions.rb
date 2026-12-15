class CreateRailsPlatformSessions < ActiveRecord::Migration[8.1]
  def change
    create_table :rails_platform_sessions, if_not_exists: true do |t|
      t.bigint :user_id, null: false, index: true
      t.string :ip_address
      t.string :user_agent
      t.timestamps
    end
  end
end
