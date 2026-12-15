import { Controller } from "@hotwired/stimulus"

// Creates or uses a passkey with the browser's WebAuthn JSON helpers. The
// server sends the options and verifies the result; this only relays them.
// Registered as "rails-platform--passkey" by the engine's importmap pins.
export default class extends Controller {
  static targets = ["button", "error", "name"]
  static values = { optionsUrl: String, url: String, unsupported: String, unsupportedUrl: String }

  connect() {
    const supported = window.isSecureContext && window.PublicKeyCredential?.parseCreationOptionsFromJSON
    // An optional offer (after sign-in) moves on instead of showing a dead end.
    if (!supported && this.unsupportedUrlValue) {
      window.Turbo ? window.Turbo.visit(this.unsupportedUrlValue, { action: "replace" }) : window.location.replace(this.unsupportedUrlValue)
      return
    }
    if (!supported) {
      this.buttonTarget.disabled = true
      this.showError(this.unsupportedValue)
    }
  }

  async register() {
    await this.run(async () => {
      const options = await this.post(this.optionsUrlValue)
      const credential = await navigator.credentials.create({ publicKey: PublicKeyCredential.parseCreationOptionsFromJSON(options) })
      return this.post(this.urlValue, { credential: credential.toJSON(), name: this.hasNameTarget ? this.nameTarget.value : "" })
    })
  }

  async signIn() {
    await this.run(async () => {
      const options = await this.post(this.optionsUrlValue)
      const credential = await navigator.credentials.get({ publicKey: PublicKeyCredential.parseRequestOptionsFromJSON(options) })
      return this.post(this.urlValue, { credential: credential.toJSON() })
    })
  }

  async run(step) {
    this.buttonTarget.disabled = true
    this.showError("")
    try {
      const result = await step()
      window.Turbo ? window.Turbo.visit(result.redirect_url) : window.location.assign(result.redirect_url)
    } catch (error) {
      // The user closing the browser prompt is not an error worth showing.
      if (error.name !== "NotAllowedError" && error.name !== "AbortError") this.showError(error.message)
      this.buttonTarget.disabled = false
    }
  }

  async post(url, body = {}) {
    const response = await fetch(url, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Accept": "application/json",
        "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content
      },
      body: JSON.stringify(body)
    })
    const json = await response.json()
    if (!response.ok) throw new Error(json.error)
    return json
  }

  showError(message) {
    this.errorTarget.textContent = message
    this.errorTarget.hidden = !message
  }
}
