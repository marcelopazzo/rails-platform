# Brings the host's users table to what RailsPlatform::Authenticatable needs,
# adding only what is missing (a fresh app gets the whole table). Apps whose
# table names the address `email` rename it to `email_address` first.
class AddRailsPlatformColumnsToUsers < ActiveRecord::Migration[8.1]
  COLUMNS = {
    webauthn_id: :string,
    email_confirmed_at: :datetime,
    email_confirmation_sent_at: :datetime,
    invitation_id: :bigint
  }.freeze

  def up
    create_table(:users) { |t| t.timestamps } unless table_exists?(:users)

    add_column :users, :email_address, :string unless column_exists?(:users, :email_address)
    add_column :users, :password_digest, :string unless column_exists?(:users, :password_digest)
    COLUMNS.each { |name, type| add_column :users, name, type unless column_exists?(:users, name) }

    add_index :users, :email_address, unique: true unless index_exists?(:users, :email_address)
    add_index :users, :webauthn_id, unique: true unless index_exists?(:users, :webauthn_id)
    add_index :users, :invitation_id unless index_exists?(:users, :invitation_id)
  end

  # Takes back only the columns no app had before the engine; the address
  # and password stay, since they hold every account.
  def down
    COLUMNS.each_key { |name| remove_column :users, name if column_exists?(:users, name) }
  end
end
