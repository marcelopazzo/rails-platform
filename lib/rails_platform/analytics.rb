module RailsPlatform
  # Product analytics, server-side feature flags and error tracking
  # (PostHog). App code calls RailsPlatform::Analytics, never PostHog
  # directly. `client` is the swap point: PostHog when configured, otherwise
  # a null client, so development and tests send nothing anywhere.
  #
  # Privacy: a user is known only by `analytics_id` (an HMAC of the id);
  # anonymous visitors are never identified, and every event goes through
  # Analytics::Scrub on its way out.
  module Analytics
    mattr_writer :client

    class << self
      def client
        @@client ||= configured? ? Posthog.new : Null.new
      end

      def configured?
        return false if RailsPlatform.config.posthog_api_key.blank?

        flag = RailsPlatform.config.analytics
        flag.respond_to?(:call) ? flag.call : flag
      end

      # Records `event` for `user` (nil: an anonymous, personless event).
      # Property keys reach the client as strings, as they leave for PostHog.
      def capture(user, event, properties = {})
        client.capture(user, event.to_s, properties.to_h.deep_stringify_keys)
      end

      # Server-side gate for a PostHog feature flag. False when PostHog is
      # off, for anonymous visitors, or when PostHog can't answer.
      def feature_enabled?(flag, user)
        user.present? && client.feature_enabled?(flag.to_s, user)
      end

      def host = RailsPlatform.config.posthog_host.to_s.chomp("/")

      # Remote config and static files come from the assets host.
      def assets_host = host.sub(%r{\Ahttps://(us|eu)\.i\.posthog\.com\z}, "https://\\1-assets.i.posthog.com")

      # PostHog's app, for the links posthog-js builds to it.
      def ui_host = host.sub(%r{\Ahttps://(us|eu)\.i\.posthog\.com\z}, "https://\\1.posthog.com")

      # PostHog's managed reverse proxy, or nil without one. The scheme may
      # be left out: posthog-js would read a bare host as a relative path.
      def proxy_host
        proxy = RailsPlatform.config.posthog_proxy_host.to_s.strip.chomp("/")
        return if proxy.empty?

        proxy.match?(%r{\Ahttps?://}i) ? proxy : "https://#{proxy}"
      end

      # Where posthog-js sends its requests: the proxy, or the app's relay.
      def browser_host = proxy_host || RailsPlatform.config.analytics_relay_path

      # For the host's CSP (connect-src): the proxy's origin, if there is
      # one; the relay is 'self'. Also while a lambda has analytics paused,
      # since the CSP is built once, at boot; not when it's off for good.
      def browser_origins
        return [] if RailsPlatform.config.posthog_api_key.blank? || RailsPlatform.config.analytics == false

        [ proxy_host&.slice(%r{\Ahttps?://[^/]+}i) ].compact
      end

      # For the host's CSP: `policy.report_uri RailsPlatform::Analytics.csp_report_uri`
      # sends violation reports to PostHog through the relay (nil while off).
      # Through the relay even with a proxy: browsers build these reports
      # themselves, and their URLs can carry tokens only the relay scrubs.
      def csp_report_uri
        "#{RailsPlatform.config.analytics_relay_path}/report/?token=#{RailsPlatform.config.posthog_api_key}" if configured?
      end

      # Starts posthog-ruby once the app's initializers have set the key.
      def start!
        return unless configured?

        PostHog.init do |config|
          config.api_key = RailsPlatform.config.posthog_api_key
          config.host = host
          # Every server event, exceptions included, passes the scrubber.
          config.before_send = ->(event) { Scrub.call(event) }
          config.on_error = proc { |status, message| Rails.logger.warn("[PostHog] #{status}: #{message}") }
        end
      end
    end

    # PostHog is off: nothing is recorded and every flag is off.
    class Null
      def capture(*) = nil
      def feature_enabled?(*) = false
    end

    # PostHog through posthog-ruby's singleton, which batches events on a
    # background thread.
    class Posthog
      def capture(user, event, properties)
        if user
          ::PostHog.capture(distinct_id: user.analytics_id, event:, properties:)
        else
          # A throwaway id and no person profile: anonymous and personless.
          ::PostHog.capture(distinct_id: SecureRandom.uuid, event:,
            properties: properties.merge("$process_person_profile" => false))
        end
      end

      # Evaluated remotely for this user only; any failure means off.
      def feature_enabled?(flag, user)
        ::PostHog.client.evaluate_flags(user.analytics_id, flag_keys: [ flag ]).enabled?(flag)
      rescue StandardError => error
        Rails.logger.warn("[analytics] flag #{flag} unavailable: #{error.class}")
        false
      end
    end
  end
end
