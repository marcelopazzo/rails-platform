require_relative "lib/rails_platform/version"

Gem::Specification.new do |spec|
  spec.name        = "rails_platform"
  spec.version     = RailsPlatform::VERSION
  spec.authors     = [ "Marcelo Pazzo" ]
  spec.homepage    = "https://github.com/marcelopazzo/rails-platform"
  spec.summary     = "A shared foundation for Rails apps: accounts, passkeys, invitations and analytics behind flags."
  spec.license     = "MIT"
  spec.required_ruby_version = ">= 4.0"

  # Installed from GitHub, never pushed to RubyGems.
  spec.metadata["allowed_push_host"] = "https://example.invalid"
  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = spec.homepage

  spec.files = Dir.chdir(File.expand_path(__dir__)) do
    Dir["{app,config,db,lib,vendor}/**/*", "README.md", "LICENSE"]
  end

  spec.add_dependency "rails", ">= 8.1.4"
  spec.add_dependency "bcrypt", "~> 3.1"
  spec.add_dependency "webauthn", "~> 3.5"
  spec.add_dependency "posthog-ruby", "~> 3.46"
  spec.add_dependency "posthog-rails", "~> 3.28"
end
