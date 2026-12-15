module RailsPlatform
  module Analytics
    # Strips personal and financial data from every event before it leaves
    # for PostHog: posthog-ruby's before_send, and CSP reports in the relay.
    # app/javascript/rails_platform/lib/analytics_scrub.js applies the same
    # rules in the browser, so keep the two in step.
    #
    # What it does to an event's properties (and the $set / $set_once in them):
    # - drops $ip, $job_arguments (whole records), $request_params (form
    #   bodies) and page titles;
    # - replaces the value of any key naming personal or financial data
    #   (email, CPF, account number, amount, name, description...) with
    #   [FILTERED], plus the app's config.analytics_sensitive_keys;
    # - reduces URLs and paths to their shape: no query string or fragment,
    #   ids and tokens in path segments replaced with :id / :token, and the
    #   segments the app lists in config.analytics_masked_path_segments;
    # - masks, in every other string (exception messages included), the
    #   app's config.analytics_text_masks first, then emails, CPF, CNPJ,
    #   card numbers, phone numbers, CEPs, long digit runs, money amounts and
    #   tokens.
    # Ids PostHog needs to stitch events together (session, device, distinct
    # id, page view), user agents, library versions and stack traces pass untouched.
    module Scrub
      FILTERED = "[FILTERED]".freeze

      DROPPED_KEYS = %w[$ip $job_arguments $request_params $title title].freeze

      SENSITIVE_KEYS = [
        "passw", "secret", "token", "credential", "api_?key", "auth", "cookie", "session_key",
        "e_?mail", "cpf", "cnpj", "\\brg\\b", "phone", "telefone", "celular", "whatsapp",
        "account_?(?:number|identifier|digit|code)", "agenc", "bank_?branch", "iban", "pix",
        "card_?number", "last_?4", "last_?four", "cvv", "cvc", "expir",
        "amount", "balance", "valor", "saldo", "price", "salary", "income", "total_cents", "_cents$",
        "address", "endereco", "zip", "cep$", "birth", "nascimento", "(?:^|_)otp(?:_|$)",
        "^(?:first_|last_|full_|user_|family_)?name$", "description", "memo", "payee", "payer",
        "merchant", "counterparty", "beneficiar", "content", "message_text", "prompt", "chat_id"
      ].freeze

      # Values PostHog needs verbatim. (The browser twin also keeps "token",
      # its project key; server events never carry one, so here it's filtered.)
      UNTOUCHED_KEYS = %w[
        distinct_id $device_id $session_id $window_id $insert_id $anon_distinct_id
        $user_agent $raw_user_agent $lib $lib_version $exception_fingerprint
        $pageview_id $prev_pageview_id $feature_flag_request_id $user_id $trace_id $span_id
        stacktrace
      ].freeze

      URL_KEY = /url|href|pathname|referr?er|\A\$request_path\z/i

      TEXT_MASKS = [
        [ /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/, "[EMAIL]" ],
        [ /Bearer\s+\S+/i, "Bearer [TOKEN]" ],
        [ /(?:phx|phc|sk|pk)_[A-Za-z0-9]+/, "[TOKEN]" ],
        [ /[A-Za-z0-9_-]{32,}/, "[TOKEN]" ],
        [ /\d{2}\.?\d{3}\.?\d{3}\/?\d{4}-?\d{2}/, "[CNPJ]" ],
        [ /\d{3}\.?\d{3}\.?\d{3}-?\d{2}/, "[CPF]" ],
        [ /R\$\s*-?\s*\d[\d.,]*/, "[AMOUNT]" ],
        [ /(?:\d{4}[ -]?){3}\d{1,4}/, "[CARD]" ],
        [ /(?<!\d)(?:(?:\+55\s?)?\(?\d{2}\)?[\s-]?)?(?:9\s?)?\d{4}[\s-]\d{4}(?!\d)/, "[PHONE]" ],
        [ /(?<!\d)\d{5}-\d{3}(?!\d)/, "[CEP]" ],
        [ /\d{1,3}(?:\.\d{3})+,\d{2}|\d+,\d{2}/, "[AMOUNT]" ],
        [ /\d+\.\d{2}(?![.\d])/, "[AMOUNT]" ],
        [ /\d{4,}-\d{1,2}|\d{5,}/, "[NUMBER]" ]
      ].freeze

      module_function

      # PostHog's before_send: receives the whole event, returns it scrubbed.
      def call(event)
        return event unless event.is_a?(Hash)

        event = event.dup
        [ :properties, "properties", :$set, "$set", :$set_once, "$set_once" ].each do |field|
          event[field] = scrub_hash(event[field]) if event[field].is_a?(Hash)
        end
        event
      end

      def scrub_hash(hash)
        hash.each_with_object({}) do |(key, value), clean|
          name = key.to_s
          next if DROPPED_KEYS.include?(name)

          clean[key] = scrub_value(name, value)
        end
      end

      def scrub_value(name, value)
        return value if UNTOUCHED_KEYS.include?(name)
        return FILTERED if sensitive_key?(name)

        case value
        when Hash then scrub_hash(value)
        when Array then value.map { |item| scrub_value(name, item) }
        when String then url?(name, value) ? url(value) : text(value)
        else value
        end
      end

      # The default keys plus the app's own, as one pattern.
      def sensitive_pattern
        Regexp.new((SENSITIVE_KEYS + Array(RailsPlatform.config.analytics_sensitive_keys)).join("|"), Regexp::IGNORECASE)
      end

      # PostHog's own $-keys are left to the value masks (several contain
      # words like "content"), except Rails.error context, which arrives as
      # $context_<our key>.
      def sensitive_key?(name)
        name = name.delete_prefix("$context_")
        !name.start_with?("$") && name.match?(sensitive_pattern)
      end

      # By key ($current_url, $referrer...) or by value: posthog-js also nests
      # URLs under short keys, e.g. $set_once.$initial_person_info.u / .r.
      def url?(name, value)
        name.match?(URL_KEY) || value.match?(%r{\Ahttps?://}i)
      end

      # "https://host/payables/123/edit?x=1#y" -> "https://host/payables/:id/edit"
      def url(value)
        base = value.split(/[?#]/, 2).first.to_s
        prefix = base[%r{\A[a-z][a-z0-9+.-]*://[^/]*}i].to_s
        masked_after = RailsPlatform.config.analytics_masked_path_segments.to_h.transform_keys(&:to_s)
        segments = base.delete_prefix(prefix).split("/", -1)
        path = segments.each_with_index.map do |segment, index|
          previous = segments[index - 1] if index.positive?
          masked_after.key?(previous) && segment.present? ? masked_after[previous] : path_segment(segment)
        end.join("/")
        text(prefix + path)
      end

      def path_segment(segment)
        if segment.match?(/\A\d+\z/) then ":id"
        elsif segment.match?(/\A[A-Za-z0-9_-]{20,}\z/) || segment.match?(/\A[0-9a-f-]{32,}\z/i) then ":token"
        else segment
        end
      end

      # The app's masks ({ "regex source" => "[REPLACEMENT]" }, sources both
      # Ruby and JavaScript read alike), ahead of the defaults.
      def text_masks
        extra = RailsPlatform.config.analytics_text_masks.to_h.map { |source, replacement| [ Regexp.new(source.to_s), replacement.to_s ] }
        extra + TEXT_MASKS
      end

      def text(value)
        text_masks.reduce(value) { |masked, (pattern, replacement)| masked.gsub(pattern, replacement) }
      end
    end
  end
end
