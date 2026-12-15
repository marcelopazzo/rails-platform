module RailsPlatform
  module Captcha
    # Checks a Turnstile token with Cloudflare's siteverify. Only the secret
    # and the token are sent, never the visitor's IP. When Cloudflare can't
    # be reached the request passes (and the failure is reported): rate
    # limits stay as the backstop, and an outage never locks everyone out.
    class Turnstile
      ORIGIN = "https://challenges.cloudflare.com"
      VERIFY_URL = "#{ORIGIN}/turnstile/v0/siteverify"

      class Unavailable < StandardError; end

      # Short timeouts: the check runs inside the request, and a stalled
      # Cloudflare must not hold the few web threads.
      HTTP_POST = lambda do |url, form|
        uri = URI(url)
        request = Net::HTTP::Post.new(uri).tap { |post| post.set_form_data(form) }
        response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 2, read_timeout: 3, write_timeout: 3) do |http|
          http.request(request)
        end
        [ response.code.to_i, response.body.to_s ]
      rescue Timeout::Error, EOFError, IOError, SystemCallError, SocketError, OpenSSL::SSL::SSLError => e
        raise Unavailable, "#{e.class}: #{e.message}"
      end

      def initialize(secret_key:, http: HTTP_POST)
        @secret_key = secret_key
        @http = http
      end

      def verify(token)
        return false if token.blank?

        status, body = http.call(VERIFY_URL, { "secret" => secret_key, "response" => token.to_s })
        raise Unavailable, "siteverify returned #{status}" if status >= 500

        JSON.parse(body)["success"] == true
      rescue Unavailable, JSON::ParserError => e
        Rails.error.report(e, handled: true, context: { service: "turnstile" })
        true
      end

      private
        attr_reader :secret_key, :http
    end
  end
end
