require "test_helper"

class AnalyticsScrubTest < ActiveSupport::TestCase
  Scrub = RailsPlatform::Analytics::Scrub

  PERSONAL_DATA = [
    "maria.silva@example.com", "123.456.789-09", "76543218909", "12.345.678/0001-95",
    "4111 1111 1111 1111", "4111111111111111", "98765-4", "7654321", "R$ 1.234,56",
    "1.234,56", "1234.56", "phx_3xAmPlEtOkEn", "Maria Silva", "Aluguel apto 42"
  ].freeze

  def event_full_of_personal_data
    {
      type: "capture",
      event: "$exception",
      distinct_id: "abc123",
      properties: {
        "$ip" => "203.0.113.7",
        "$job_arguments" => [ { "email" => "maria.silva@example.com" } ],
        "$request_params" => { "payable" => { "name" => "Aluguel apto 42", "amount" => "1234.56" } },
        "$title" => "Maria Silva",
        "$current_url" => "https://app.example.com/payables/7654321/edit?email=maria.silva@example.com#R$ 1.234,56",
        "$referrer" => "https://app.example.com/passwords/AbCdEfGhIjKlMnOpQrStUvWx/edit",
        "$request_path" => "/bank_accounts/7654321",
        "$exception_list" => [
          {
            "type" => "RuntimeError",
            "value" => "Card 4111 1111 1111 1111 (4111111111111111) of maria.silva@example.com, CPF 123.456.789-09 " \
                       "or 76543218909, CNPJ 12.345.678/0001-95, account 98765-4 / 7654321, R$ 1.234,56, " \
                       "1.234,56, 1234.56, token phx_3xAmPlEtOkEn, Bearer s3cr3t",
            "stacktrace" => { "type" => "raw", "frames" => [ { "filename" => "app/jobs/x.rb", "lineno" => 12 } ] }
          }
        ],
        "$context_chat_id" => 7654321,
        "$context_description" => "Aluguel apto 42",
        "email" => "maria.silva@example.com",
        "cpf" => "76543218909",
        "account_number" => "98765-4",
        "amount_cents" => 123_456,
        "balance" => "1.234,56",
        "name" => "Maria Silva",
        "description" => "Aluguel apto 42",
        "password" => "hunter2",
        "$set" => { "email" => "maria.silva@example.com", "full_name" => "Maria Silva" },
        "$session_id" => "019b0c1e-aaaa-7abc-9def-a1b2c3d4e5f6",
        "$user_agent" => "Mozilla/5.0 Chrome/131.0.6778.86",
        "$lib_version" => "3.46.1",
        "$exception_fingerprint" => "a1b2c3d4e5f60718293a4b5c6d7e8f90"
      }
    }
  end

  test "no personal or financial data survives" do
    serialized = Scrub.call(event_full_of_personal_data).to_json

    PERSONAL_DATA.each do |value|
      assert_not_includes serialized, value.to_json.delete('"'), "#{value} leaked: #{serialized}"
    end
    %w[hunter2 s3cr3t 203.0.113.7].each { |value| assert_not_includes serialized, value }
  end

  test "drops the IP, job arguments, request params and page title" do
    properties = Scrub.call(event_full_of_personal_data)[:properties]

    %w[$ip $job_arguments $request_params $title].each { |key| assert_not properties.key?(key), key }
  end

  test "reduces URLs and paths to their shape" do
    properties = Scrub.call(event_full_of_personal_data)[:properties]

    assert_equal "https://app.example.com/payables/:id/edit", properties["$current_url"]
    assert_equal "https://app.example.com/passwords/:token/edit", properties["$referrer"]
    assert_equal "/bank_accounts/:id", properties["$request_path"]
  end

  test "filters sensitive keys, nested and in Rails.error context" do
    properties = Scrub.call(event_full_of_personal_data)[:properties]

    %w[email cpf account_number amount_cents balance name description password $context_description].each do |key|
      assert_equal "[FILTERED]", properties[key], key
    end
    assert_equal({ "email" => "[FILTERED]", "full_name" => "[FILTERED]" }, properties["$set"])
  end

  test "keeps what PostHog needs: ids, user agent, versions, stack traces and the event shape" do
    original = event_full_of_personal_data
    scrubbed = Scrub.call(original)
    properties = scrubbed[:properties]

    assert_equal "abc123", scrubbed[:distinct_id]
    %w[$session_id $user_agent $lib_version $exception_fingerprint].each do |key|
      assert_equal original[:properties][key], properties[key], key
    end
    assert_equal original[:properties]["$exception_list"].first["stacktrace"], properties["$exception_list"].first["stacktrace"]
    assert_match "Card [CARD]", properties["$exception_list"].first["value"]
  end

  test "scrubs URLs found by value, like posthog-js' $initial_person_info" do
    event = { properties: { "$set_once" => { "$initial_person_info" => {
      "u" => "https://app.example.com/invitations/AbCdEf123456AbCdEf123456?email_address=a@b.co",
      "r" => "https://app.example.com/payables/42?q=aluguel"
    } } } }

    info = Scrub.call(event)[:properties]["$set_once"]["$initial_person_info"]

    assert_equal "https://app.example.com/invitations/:token", info["u"]
    assert_equal "https://app.example.com/payables/:id", info["r"]
  end

  test "the app adds its own sensitive keys and masked path segments" do
    with_config(analytics_sensitive_keys: %w[handle nick], analytics_masked_path_segments: { "players" => ":handle" }) do
      properties = Scrub.call({ properties: {
        "nick_account" => "x", "handle" => "john", "$current_url" => "https://app.example.com/players/john_doe/trophies"
      } })[:properties]

      assert_equal "[FILTERED]", properties["nick_account"]
      assert_equal "[FILTERED]", properties["handle"]
      assert_equal "https://app.example.com/players/:handle/trophies", properties["$current_url"]
    end
  end

  test "masks phone numbers and CEPs" do
    text = "ligue (11) 98765-4321, +55 21 3456-7890, (11) 98765 4321, 11 9 8765-4321 ou tel98765-4321; CEP 01310-100, cepé01310-100"

    assert_equal "ligue [PHONE], [PHONE], [PHONE], [PHONE] ou tel[PHONE]; CEP [CEP], cepé[CEP]", Scrub.text(text)
  end

  test "the app adds its own text masks, ahead of the defaults" do
    with_config(analytics_text_masks: { "\\bPLR-[A-Z0-9]{6}\\b" => "[PLAYER]" }) do
      properties = Scrub.call({ properties: { "$exception_message" => "no player PLR-AB12CD (maria@example.com)" } })[:properties]

      assert_equal "no player [PLAYER] ([EMAIL])", properties["$exception_message"]
    end
  end

  test "leaves ordinary text and PostHog's own keys readable" do
    event = { event: "$pageleave", properties: { "$prev_pageview_max_content_height" => 1200, "$pathname" => "/payables", "$exception_message" => "undefined method 'foo' for nil" } }

    assert_equal event[:properties], Scrub.call(event)[:properties]
  end

  test "tolerates events without properties and string-keyed events" do
    assert_equal({ event: "x" }, Scrub.call({ event: "x" }))
    assert_equal({ "properties" => { "email" => "[FILTERED]" } }, Scrub.call({ "properties" => { "email" => "a@b.co" } }))
    assert_nil Scrub.call(nil)
  end

  test "keeps the ids PostHog pairs page views with and scrubs person properties set at the top level" do
    event = { event: "$identify", "$set" => { "email" => "maria@example.com" }, "$set_once" => { "plan" => "ana@example.com" },
      properties: { "$pageview_id" => "019b0c1e-bbbb-7abc-9def-a1b2c3d4e5f6", "$prev_pageview_id" => "019b0c1e-cccc-7abc-9def-a1b2c3d4e5f6" } }

    scrubbed = Scrub.call(event)

    assert_equal({ "email" => "[FILTERED]" }, scrubbed["$set"])
    assert_equal({ "plan" => "[EMAIL]" }, scrubbed["$set_once"])
    assert_equal "019b0c1e-bbbb-7abc-9def-a1b2c3d4e5f6", scrubbed[:properties]["$pageview_id"]
    assert_equal "019b0c1e-cccc-7abc-9def-a1b2c3d4e5f6", scrubbed[:properties]["$prev_pageview_id"]
  end
end
