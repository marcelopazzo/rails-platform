module RailsPlatform
  module AnalyticsHelper
    # Data attributes that start posthog-js (the rails-platform--analytics
    # Stimulus controller), for the layout's <body>:
    #   <%= tag.body data: rails_platform_analytics_data do %>
    # Empty while PostHog is off, so the browser loads nothing. A signed-in
    # visitor brings their anonymous analytics id; others stay unidentified.
    def rails_platform_analytics_data
      return {} unless RailsPlatform::Analytics.configured?

      config = RailsPlatform.config
      {
        controller: "rails-platform--analytics",
        rails_platform__analytics_key_value: config.posthog_api_key,
        rails_platform__analytics_host_value: RailsPlatform::Analytics.browser_host,
        rails_platform__analytics_ui_host_value: RailsPlatform::Analytics.ui_host,
        rails_platform__analytics_surveys_value: config.analytics_surveys,
        rails_platform__analytics_sensitive_keys_value: Array(config.analytics_sensitive_keys).to_json,
        rails_platform__analytics_masked_segments_value: config.analytics_masked_path_segments.to_h.to_json,
        rails_platform__analytics_text_masks_value: config.analytics_text_masks.to_h.transform_keys(&:to_s).to_json,
        rails_platform__analytics_distinct_id_value: (current_user&.analytics_id if respond_to?(:current_user, true))
      }.compact
    end
  end
end
