require "net/http"

module RailsPlatform
  module Analytics
    # Forwards posthog-js' requests from the app's own origin to PostHog, so
    # ad blockers don't drop them and the CSP names no PostHog host. Only
    # PostHog's two hosts are ever reached (remote config and static files
    # from the assets host, everything else from the ingest host), and only
    # the headers PostHog's proxy reference asks for go along: payload
    # type/encoding, user agent, the SDK's PostHog-* headers, and
    # Authorization only when it is the project token. Never cookies. The
    # visitor's address goes as X-Forwarded-For.
    #
    # What comes back is served from the app's own origin, where the CSP
    # trusts 'self', so nothing PostHog hosts for other customers may come
    # back as a script or a page: remote config (which carries a project's
    # own site apps) is relayed for this app's project key only, and outside
    # PostHog's static files every answer is JSON or plain text. Both rules
    # read the path, so only paths that every server reads the same way are
    # relayed: PostHog's edge collapses "//" and resolves dot segments,
    # which would turn "/array//<another key>/config.js" into someone
    # else's remote config after it passed the check here.
    #
    # With PostHog's managed proxy (config.posthog_proxy_host) the browser
    # goes there instead, and only CSP reports are relayed.
    class Relay
      # Paths as posthog-js writes them ("/e/", "/array/<key>/config.js",
      # "/static/surveys.js"): plain segments, no empty or dot segments,
      # no percent-encoding, no backslashes.
      PLAIN_PATH = %r{\A(?:/[A-Za-z0-9_-][A-Za-z0-9_.-]*)+/?\z}
      CSP_REPORT_PATH = "/report/"
      ASSET_PATHS = %r{\A/(?:static|array)/}
      REMOTE_CONFIG = %r{\A/array/([^/]+)(?:/|\z)}
      INERT_TYPES = %r{\A(?:application/json|text/plain)(?:\s*;|\z)}i
      FORWARDED_HEADERS = %w[Content-Type Content-Encoding User-Agent].freeze
      SDK_HEADER = /\APostHog-[A-Za-z-]+\z/i
      PROJECT_TOKEN = /\ABearer phc_\w+\z/
      RETURNED_HEADERS = %w[Content-Type Cache-Control].freeze
      MAX_BODY = 2.megabytes

      Response = Data.define(:status, :headers, :body)
      class Unavailable < StandardError; end

      # Short timeouts: a relayed request holds one of the few web threads.
      # No Accept-Encoding of ours: Net::HTTP asks for gzip and inflates it.
      HTTP = lambda do |method, uri, headers, body|
        request = Net::HTTPGenericRequest.new(method, body.present?, true, uri, headers)
        request.body = body if body.present?
        response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 2, read_timeout: 5, write_timeout: 5) do |http|
          http.request(request)
        end
        Response.new(status: response.code.to_i, headers: RETURNED_HEADERS.to_h { |name| [ name, response[name] ] }.compact, body: response.body.to_s)
      rescue Timeout::Error, EOFError, IOError, SystemCallError, SocketError, OpenSSL::SSL::SSLError,
             Net::HTTPBadResponse, Net::ProtocolError, Zlib::Error => e
        raise Unavailable, "#{e.class}: #{e.message}"
      end

      cattr_accessor :http, default: HTTP # swap point for tests

      def initialize(http: self.class.http)
        @http = http
      end

      # False for a path that isn't plain, for another project's remote
      # config, and for all but CSP reports when there is a proxy.
      def self.relayable?(path)
        return false unless path.match?(PLAIN_PATH)
        return path == CSP_REPORT_PATH if Analytics.proxy_host

        token = path[REMOTE_CONFIG, 1]
        token.nil? || ActiveSupport::SecurityUtils.secure_compare(token, RailsPlatform.config.posthog_api_key.to_s)
      end

      # `path` is what follows the relay prefix ("/e/", "/array/<key>/config").
      def forward(method:, path:, query:, headers:, body:, client_ip:)
        outgoing = headers.select { |name, value| value.present? && forwarded?(name, value) }
          .merge("X-Forwarded-For" => client_ip.to_s).compact_blank
        response = @http.call(method, upstream_uri(path, query), outgoing, body)
        path.match?(ASSET_PATHS) ? response : inert(response)
      end

      # Built from parts, so no path can change the host.
      def upstream_uri(path, query)
        base = URI(path.match?(ASSET_PATHS) ? Analytics.assets_host : Analytics.host)
        URI::HTTPS.build(host: base.host, port: base.port, path: "/#{path.delete_prefix("/")}", query: query.presence)
      end

      private
        # An ingest answer of any other type goes out as plain text: with
        # nosniff, the browser neither runs nor renders it.
        def inert(response)
          type = response.headers["Content-Type"]
          return response if type.nil? || type.match?(INERT_TYPES)

          response.with(headers: response.headers.merge("Content-Type" => "text/plain; charset=utf-8"))
        end

        def forwarded?(name, value)
          FORWARDED_HEADERS.include?(name) || name.match?(SDK_HEADER) ||
            (name == "Authorization" && value.match?(PROJECT_TOKEN))
        end
    end
  end
end
