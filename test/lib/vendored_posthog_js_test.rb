require "test_helper"

class VendoredPosthogJsTest < ActiveSupport::TestCase
  VENDOR = RailsPlatform::Engine.root.join("vendor/javascript")

  test "the vendored build ships with its license, inside the gem" do
    license = VENDOR.join("posthog-js.LICENSE").read

    assert_includes license, "Apache License"
    assert_includes license, "MIT License"
    assert_includes license, "sourceMappingURL comment removed"

    gemspec = Gem::Specification.load(RailsPlatform::Engine.root.join("rails_platform.gemspec").to_s)
    assert_includes gemspec.files, "vendor/javascript/posthog-js.LICENSE"
  end

  test "the vendored build keeps its version header and points at no source map" do
    js = VENDOR.join("posthog-js.js").read

    assert_match %r{\A// posthog-js \d+\.\d+\.\d+, dist/module\.full\.no-external\.js }, js
    assert_no_match(/sourceMappingURL/, js)
  end
end
