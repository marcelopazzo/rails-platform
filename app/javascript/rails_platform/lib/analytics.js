// posthog-js setup, started by the rails-platform--analytics controller from
// the <body> data attributes (present only when PostHog is configured).
// posthog-js itself is fetched on demand, so pages pay nothing while it's
// off. Other code awaits `ready` before using it; it never resolves while
// PostHog is off.
import { beforeSend, configure, scrubObject } from "rails_platform/lib/analytics_scrub"

let loading = null
let markReady
export const ready = new Promise((resolve) => { markReady = resolve })

// Attribution posthog-js keeps for person properties and sends with flag
// requests, outside before_send: the landing URL and referrer
// ($initial_person_info) and the initial referrer and campaign props. It is
// recorded on first use, so record it now and mask it before anything (a
// flag request, a capture) reads it; again after reset().
function maskInitialPersonInfo(instance) {
  const persistence = instance.persistence
  if (!persistence) return
  persistence.set_initial_person_info?.()
  const initial = Object.fromEntries(Object.entries(persistence.props || {}).filter(([key]) => key.startsWith("$initial")))
  if (Object.keys(initial).length) persistence.register(scrubObject(initial))
}

// `host` is the app's own relay (RailsPlatform::AnalyticsRelayController),
// which forwards to PostHog, or PostHog's managed proxy on a subdomain of
// the app's (config.posthog_proxy_host).
// `uiHost` is PostHog's app, for the links posthog-js builds to it.
export function start({ key, host, uiHost, surveys = false, sensitiveKeys = [], maskedSegments = {}, textMasks = {} }) {
  configure({ sensitiveKeys, maskedSegments, textMasks })
  loading ||= import("posthog-js").then(({ default: posthog }) => {
    posthog.init(key, {
      api_host: host,
      ui_host: uiHost,
      // The proxy is on the app's own domain, so a beacon would take the
      // parent domain's cookies there (the relay drops them); fetch doesn't.
      disable_beacon: /^https?:/i.test(host),
      person_profiles: "identified_only",
      capture_pageview: "history_change", // Turbo navigates with pushState
      capture_pageleave: true,
      capture_exceptions: true,           // browser error tracking
      // Web vitals. This setting overrides PostHog's panel toggle.
      capture_performance: { web_vitals: true, network_timing: false },
      disable_external_dependency_loading: true, // everything is in the bundle
      // No session recording and no autocapture: recordings and clicked
      // texts carry what the pages show (names, amounts, ids).
      disable_session_recording: true,
      autocapture: false,
      rageclick: false,
      // Pinned off rather than left to the project's settings in PostHog:
      // heatmap data is keyed by the page's full URL (tokens, query
      // strings), and keys pass the scrubber; dead clicks capture elements.
      capture_heatmaps: false,
      capture_dead_clicks: false,
      disable_surveys: !surveys,
      disable_web_experiments: true,
      // Also pinned off: what PostHog could otherwise switch on from its
      // side, putting its content in the page (product tours, the
      // conversations widget, site apps) or sending out what before_send
      // never sees (console logs, which have a hook of their own).
      disable_product_tours: true,
      disable_conversations: true,
      opt_in_site_apps: false,
      logs: { captureConsoleLogs: false, beforeSend: () => null },
      mask_all_text: true,
      mask_all_element_attributes: true,
      mask_personal_data_properties: true,
      custom_personal_data_properties: ["email_address", "token", "code", "state"],
      // The landing URL and referrer also go out with flag requests, outside
      // before_send: hold the first flags load until they're masked.
      advanced_disable_feature_flags_on_first_load: true,
      before_send: beforeSend,
      loaded: (instance) => {
        maskInitialPersonInfo(instance)
        instance.reloadFeatureFlags()
        markReady(instance)
      }
    })
    return posthog
  })
  return loading
}

// Signed in: the anonymous id (analytics_id). Signed out after being
// identified: reset, so the next person on this browser isn't linked.
export function identify(posthog, distinctId) {
  if (distinctId) {
    if (posthog.get_distinct_id() !== distinctId) posthog.identify(distinctId)
  } else if (posthog.get_property("$user_state") === "identified") {
    posthog.reset()
    maskInitialPersonInfo(posthog)
  }
}
