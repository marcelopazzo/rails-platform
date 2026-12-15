module RailsPlatform
  # posthog-js' requests, relayed to PostHog from the app's own origin
  # (Analytics::Relay); drawn automatically at config.analytics_relay_path.
  # ActionController::API: no session, cookies, CSRF or sign-in gate
  # (anonymous visitors' events must pass too), and bodies (often gzip) go
  # through untouched. A 404 while PostHog is off.
  class AnalyticsRelayController < ActionController::API
    CSP_REPORT_PATH = "/report/"

    wrap_parameters false
    # Rails logs the parsed body as "Parameters:"; a relayed payload has no
    # business in the app's logs, so every parameter here is filtered.
    def process_action(...)
      request.set_header("action_dispatch.parameter_filter", [ /./ ])
      super
    end
    before_action { head :not_found unless Analytics.configured? }

    def forward
      return head(:not_found) unless Analytics::Relay.relayable?(relayed_path)
      return head(:content_too_large) if request.content_length.to_i > Analytics::Relay::MAX_BODY

      # raw_post, not body.read: logging the parameters parses a form body
      # (posthog-js sends /flags/ as "data=<base64>") and leaves the stream
      # at its end; raw_post keeps a copy.
      body = request.post? ? request.raw_post : nil
      return head(:content_too_large) if body && body.bytesize > Analytics::Relay::MAX_BODY

      body = scrubbed_csp_report(body) if body && relayed_path == CSP_REPORT_PATH

      relayed = Analytics::Relay.new.forward(method: request.request_method, path: relayed_path,
        query: request.query_string, body:, client_ip: request.remote_ip, headers: request_headers)
      relayed.headers.each { |name, value| response.headers[name] = value }
      # The relay's own promise, whatever the app's default headers are.
      response.headers["X-Content-Type-Options"] = "nosniff"
      self.status = relayed.status
      self.response_body = relayed.body
    rescue Analytics::Relay::Unavailable => e
      Rails.logger.warn("[PostHog relay] #{e.message}")
      head :bad_gateway
    rescue URI::Error, JSON::ParserError
      head :bad_request
    end

    private
      # Browsers build CSP reports themselves, so posthog-js' before_send
      # never sees them: the server scrubber runs here instead.
      def scrubbed_csp_report(body)
        Analytics::Scrub.scrub_value("csp-report", JSON.parse(body)).to_json
      end

      # Candidates only: the relay decides what it forwards.
      def request_headers
        sdk_headers = request.headers.env.filter_map do |key, value|
          next unless key.start_with?("HTTP_POSTHOG_")

          [ key.delete_prefix("HTTP_").split("_").map(&:capitalize).join("-").sub(/\APosthog-/, "PostHog-"), value ]
        end
        (Analytics::Relay::FORWARDED_HEADERS + [ "Authorization" ]).index_with { |name| request.headers[name] }.merge(sdk_headers.to_h)
      end

      # The router drops a trailing slash ("/e/"); PostHog's endpoints carry it.
      def relayed_path
        request.original_fullpath.split("?", 2).first.delete_prefix(RailsPlatform.config.analytics_relay_path)
      end
  end
end
