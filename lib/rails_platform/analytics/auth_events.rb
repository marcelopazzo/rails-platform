module RailsPlatform
  module Analytics
    # Turns the engine's account notifications into PostHog events
    # (sign_in, sign_up, sign_out, password_reset), with the method used
    # ("password", "passkey", "invitation") as a property.
    module AuthEvents
      EVENTS = %w[sign_in sign_up sign_out password_reset].freeze

      def self.subscribe
        return if @subscribed

        @subscribed = true
        EVENTS.each do |event|
          ActiveSupport::Notifications.subscribe("#{event}.rails_platform") do |*, payload|
            next unless RailsPlatform.config.analytics_auth_events

            properties = payload.slice(:method).transform_keys(&:to_s)
            Analytics.capture(payload[:user], event, properties)
          end
        end
      end
    end
  end
end
