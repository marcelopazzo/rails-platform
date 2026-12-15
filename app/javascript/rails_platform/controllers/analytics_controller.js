import { Controller } from "@hotwired/stimulus"
import { start, identify } from "rails_platform/lib/analytics"

// On <body> while PostHog is configured (rails_platform_analytics_data).
// Turbo replaces <body> on each visit, so this reconnects and keeps the
// identity in step with the session (sign-in, sign-out).
export default class extends Controller {
  static values = {
    key: String, host: String, uiHost: String, distinctId: String,
    surveys: Boolean, sensitiveKeys: Array, maskedSegments: Object, textMasks: Object
  }

  connect() {
    start({
      key: this.keyValue, host: this.hostValue, uiHost: this.uiHostValue, surveys: this.surveysValue,
      sensitiveKeys: this.sensitiveKeysValue, maskedSegments: this.maskedSegmentsValue, textMasks: this.textMasksValue
    })
      .then((posthog) => identify(posthog, this.distinctIdValue))
      .catch((error) => console.warn("[analytics] posthog-js failed to start", error))
  }
}
