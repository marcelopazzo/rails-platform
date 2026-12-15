require "test_helper"
require "open3"

# The browser scrubber (analytics_scrub.js) must treat events like the
# server's (Analytics::Scrub). Runs the JS in Node on the same event and
# compares; skipped where Node isn't installed.
class AnalyticsScrubParityTest < ActiveSupport::TestCase
  SCRUB_JS = RailsPlatform::Engine.root.join("app/javascript/rails_platform/lib/analytics_scrub.js")

  setup { skip "Node is not installed" unless system("node", "--version", out: File::NULL, err: File::NULL) }

  test "the browser scrubber gives the same result as the server's" do
    properties = {
      "$current_url" => "https://app.example.com/players/john_doe/trophies?email_address=a@b.co#x",
      "$referrer" => "https://app.example.com/passwords/AbCdEfGhIjKlMnOpQrStUvWx/edit",
      "$pathname" => "/payables/7654321",
      "$ip" => "203.0.113.7", "title" => "John's trophies",
      "email" => "maria@example.com", "handle" => "john", "amount_cents" => 1234, "kind" => "pdf",
      "note_text" => "pay R$ 1.234,56 to maria@example.com, card 4111 1111 1111 1111, call (11) 98765-4321 or é98765 4321 at CEP 01310-100 (cepé01310-100), ref id_76543210 or x12345678901, player PLR-AB12CD",
      "$set_once" => { "$initial_person_info" => { "u" => "https://app.example.com/invitations/AbCdEf123456AbCdEf123456?x=1" } },
      "$session_id" => "019b0c1e-aaaa-7abc-9def-a1b2c3d4e5f6", "$pageview_id" => "019b0c1e-bbbb-7abc-9def-a1b2c3d4e5f6", "$lib_version" => "1.458.9"
    }
    masks = { "\\bPLR-[A-Z0-9]{6}\\b" => "[PLAYER]" }
    config = { analytics_sensitive_keys: %w[handle], analytics_masked_path_segments: { "players" => ":handle" }, analytics_text_masks: masks }

    server = with_config(**config) { RailsPlatform::Analytics::Scrub.call({ properties: })[:properties] }
    browser = run_browser_scrubber(properties, sensitiveKeys: %w[handle], maskedSegments: { "players" => ":handle" }, textMasks: masks)

    assert_equal server, browser
    assert_equal "https://app.example.com/players/:handle/trophies", browser["$current_url"]
    assert_match "player [PLAYER]", browser["note_text"]
    assert_equal "019b0c1e-bbbb-7abc-9def-a1b2c3d4e5f6", browser["$pageview_id"]
  end

  private
    def run_browser_scrubber(properties, options)
      script = <<~JS
        const scrub = await import(#{SCRUB_JS.to_s.to_json})
        scrub.configure(#{options.to_json})
        process.stdout.write(JSON.stringify(scrub.beforeSend({ properties: #{properties.to_json} }).properties))
      JS
      output, status = Open3.capture2("node", "--input-type=module", "-e", script)
      assert status.success?, "node failed"
      JSON.parse(output)
    end
end
