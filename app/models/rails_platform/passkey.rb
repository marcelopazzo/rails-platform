module RailsPlatform
  # A WebAuthn credential a user can sign in with instead of the password.
  # Only the public key is stored.
  class Passkey < ApplicationRecord
    belongs_to :user, class_name: RailsPlatform.config.user_class, inverse_of: :passkeys

    validates :external_id, presence: true, uniqueness: true
    validates :public_key, :name, presence: true
  end
end
