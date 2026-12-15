# Skips a table the app already has (its own, renamed, rows and all).
class CreateRailsPlatformPasskeys < ActiveRecord::Migration[8.1]
  def up
    create_table :rails_platform_passkeys, if_not_exists: true do |t|
      t.bigint :user_id, null: false, index: true
      t.string :external_id, null: false, index: { unique: true }
      t.text :public_key, null: false
      t.bigint :sign_count, null: false, default: 0
      t.string :name, null: false
      t.datetime :last_used_at
      t.timestamps
    end
  end

  # Rolling back leaves the table: it may be the app's own from before
  # (renamed), and it holds accounts. Drop it by hand if it must go.
  def down
  end
end
