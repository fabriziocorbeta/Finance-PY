import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["button", "status"]
  static values = {
    vapidUrl: { type: String, default: "/push_subscriptions/vapid_public_key" },
    subscribeUrl: { type: String, default: "/push_subscriptions" },
    enabledLabel: { type: String, default: "Notificaciones push activas" },
    enableLabel: { type: String, default: "Activar notificaciones push" },
    unsupportedLabel: { type: String, default: "Push no soportado en este navegador" }
  }

  async connect() {
    if (!("serviceWorker" in navigator) || !("PushManager" in window) || !("Notification" in window)) {
      if (this.hasButtonTarget) this.buttonTarget.disabled = true
      if (this.hasStatusTarget) this.statusTarget.textContent = this.unsupportedLabelValue
      return
    }

    const registration = await navigator.serviceWorker.ready
    const subscription = await registration.pushManager.getSubscription()
    this.updateUI(Boolean(subscription))
  }

  async toggle() {
    if (!("serviceWorker" in navigator) || !("PushManager" in window)) return

    const registration = await navigator.serviceWorker.ready
    const existing = await registration.pushManager.getSubscription()

    if (existing) {
      await existing.unsubscribe()
      await this.deleteSubscription(existing.endpoint)
      this.updateUI(false)
      return
    }

    const permission = await Notification.requestPermission()
    if (permission !== "granted") {
      if (this.hasStatusTarget) this.statusTarget.textContent = "Permiso de notificaciones denegado"
      return
    }

    const vapidRes = await fetch(this.vapidUrlValue)
    const { public_key } = await vapidRes.json()
    const applicationServerKey = this.urlBase64ToUint8Array(public_key)

    const subscription = await registration.pushManager.subscribe({
      userVisibleOnly: true,
      applicationServerKey
    })

    const json = subscription.toJSON()
    await fetch(this.subscribeUrlValue, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-CSRF-Token": this.csrfToken()
      },
      body: JSON.stringify({
        push_subscription: {
          endpoint: json.endpoint,
          p256dh: json.keys.p256dh,
          auth: json.keys.auth
        }
      })
    })

    this.updateUI(true)
  }

  async deleteSubscription(endpoint) {
    await fetch(`${this.subscribeUrlValue}?endpoint=${encodeURIComponent(endpoint)}`, {
      method: "DELETE",
      headers: { "X-CSRF-Token": this.csrfToken() }
    })
  }

  updateUI(subscribed) {
    if (this.hasButtonTarget) {
      this.buttonTarget.textContent = subscribed ? this.enabledLabelValue : this.enableLabelValue
    }
    if (this.hasStatusTarget) {
      this.statusTarget.textContent = subscribed ? this.enabledLabelValue : ""
    }
  }

  csrfToken() {
    return document.querySelector("meta[name='csrf-token']")?.content || ""
  }

  urlBase64ToUint8Array(base64String) {
    const padding = "=".repeat((4 - (base64String.length % 4)) % 4)
    const base64 = (base64String + padding).replace(/-/g, "+").replace(/_/g, "/")
    const rawData = window.atob(base64)
    const outputArray = new Uint8Array(rawData.length)
    for (let i = 0; i < rawData.length; ++i) {
      outputArray[i] = rawData.charCodeAt(i)
    }
    return outputArray
  }
}
