import { Controller } from "@hotwired/stimulus"

// Cloudflare Turnstile, rendered explicitly so it works on Turbo visits: the
// script loads once (with the page's CSP nonce), then each form's container
// gets its widget, which adds the `cf-turnstile-response` field. Registered
// as "rails-platform--captcha" by the engine's importmap pins.
const SCRIPT_URL = "https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit"
let loading

function loadTurnstile(nonce) {
  if (window.turnstile) return Promise.resolve(window.turnstile)
  loading ||= new Promise((resolve, reject) => {
    const script = document.createElement("script")
    script.src = SCRIPT_URL
    script.async = true
    script.nonce = nonce
    script.onload = () => resolve(window.turnstile)
    script.onerror = () => { loading = null; reject(new Error("Turnstile failed to load")) }
    document.head.appendChild(script)
  })
  return loading
}

export default class extends Controller {
  static targets = ["widget", "hint"]
  static values = { siteKey: String, language: String, theme: { type: String, default: "auto" }, nonce: String, holdSubmit: { type: Boolean, default: true } }

  async connect() {
    // A page restored from Turbo's cache may carry an old widget: start clean.
    this.widgetTarget.replaceChildren()
    this.beforeCache = () => this.reset()
    document.addEventListener("turbo:before-cache", this.beforeCache)

    // The submit waits for a token from the start; if the script never
    // loads, it comes back and the server answers with the localized message.
    this.setSubmitting(false)
    const turnstile = await loadTurnstile(this.nonceValue).catch(() => null)
    if (!this.element.isConnected) return
    if (!turnstile) return this.setSubmitting(true)

    this.widgetId = turnstile.render(this.widgetTarget, {
      sitekey: this.siteKeyValue,
      language: this.languageValue,
      theme: this.themeValue,
      appearance: "interaction-only",
      callback: () => this.setSubmitting(true),
      "expired-callback": () => this.setSubmitting(false),
      "error-callback": () => this.setSubmitting(true)
    })
  }

  // A held submit is disabled, and the note under the widget says why.
  setSubmitting(enabled) {
    if (!this.holdSubmitValue) return
    this.element.closest("form")?.querySelectorAll("[type=submit]").forEach((button) => { button.disabled = !enabled })
    if (this.hasHintTarget) this.hintTarget.hidden = enabled
  }

  disconnect() {
    document.removeEventListener("turbo:before-cache", this.beforeCache)
    this.reset()
  }

  // Turbo snapshots the page before disconnect: drop the widget and its token
  // first, so Back never shows a stale one.
  reset() {
    this.setSubmitting(true)
    if (this.widgetId !== undefined) window.turnstile?.remove(this.widgetId)
    this.widgetId = undefined
    if (this.hasWidgetTarget) this.widgetTarget.replaceChildren()
  }
}
