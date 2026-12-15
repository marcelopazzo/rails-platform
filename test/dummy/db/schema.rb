# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_15_000004) do
  create_table "rails_platform_invitations", force: :cascade do |t|
    t.string "token", null: false
    t.string "email"
    t.string "locale", null: false
    t.integer "max_uses", default: 1, null: false
    t.integer "uses_count", default: 0, null: false
    t.datetime "expires_at", null: false
    t.datetime "revoked_at"
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_rails_platform_invitations_on_created_by_id"
    t.index ["token"], name: "index_rails_platform_invitations_on_token", unique: true
    t.check_constraint "uses_count <= max_uses", name: "rails_platform_invitations_uses_within_max"
  end

  create_table "rails_platform_passkeys", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "external_id", null: false
    t.text "public_key", null: false
    t.bigint "sign_count", default: 0, null: false
    t.string "name", null: false
    t.datetime "last_used_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["external_id"], name: "index_rails_platform_passkeys_on_external_id", unique: true
    t.index ["user_id"], name: "index_rails_platform_passkeys_on_user_id"
  end

  create_table "rails_platform_sessions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_rails_platform_sessions_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "email_address"
    t.string "password_digest"
    t.string "webauthn_id"
    t.datetime "email_confirmed_at"
    t.datetime "email_confirmation_sent_at"
    t.bigint "invitation_id"
    t.index ["email_address"], name: "index_users_on_email_address", unique: true
    t.index ["invitation_id"], name: "index_users_on_invitation_id"
    t.index ["webauthn_id"], name: "index_users_on_webauthn_id", unique: true
  end
end
