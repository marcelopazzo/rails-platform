class CreateRailsPlatformPasskeys < ActiveRecord::Migration[8.1]
  def change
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
end
