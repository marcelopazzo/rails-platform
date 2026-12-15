RailsPlatform.configure do |config|
  config.app_name = "Dummy"
  config.invitations = true
  config.passkeys = true
  # Tests that sign in expect to land on their page; the offer has its own.
  config.passkey_offer = false
end
