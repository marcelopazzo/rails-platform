class CreateRailsPlatformInvitations < ActiveRecord::Migration[8.1]
  def change
    create_table :rails_platform_invitations, if_not_exists: true do |t|
      t.string :token, null: false, index: { unique: true }
      t.string :email
      t.string :locale, null: false
      t.integer :max_uses, null: false, default: 1
      t.integer :uses_count, null: false, default: 0
      t.datetime :expires_at, null: false
      t.datetime :revoked_at
      t.bigint :created_by_id, index: true
      t.timestamps
      t.check_constraint "uses_count <= max_uses", name: "rails_platform_invitations_uses_within_max"
    end
  end
end
