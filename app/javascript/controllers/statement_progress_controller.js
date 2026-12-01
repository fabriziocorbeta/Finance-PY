import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["bar", "countdown"]
  static values = {
    estimatedSeconds: { type: Number, default: 5 },
    elapsedSeconds: { type: Number, default: 0 }
  }

  connect() {
    this.elapsed = this.elapsedSecondsValue
    this.render()

    this.tickTimer = setInterval(() => {
      this.elapsed += 1
      this.render()
    }, 1000)

    this.reloadTimer = setTimeout(() => {
      if (window.Turbo) {
        window.Turbo.visit(window.location.href, { action: "replace" })
      } else {
        window.location.reload()
      }
    }, 1500)
  }

  disconnect() {
    if (this.tickTimer) clearInterval(this.tickTimer)
    if (this.reloadTimer) clearTimeout(this.reloadTimer)
  }

  render() {
    const remaining = Math.max(this.estimatedSecondsValue - this.elapsed, 0)
    const pct = Math.min(Math.max(Math.round((this.elapsed / Math.max(this.estimatedSecondsValue, 1)) * 95), 15), 95)

    if (this.hasBarTarget) {
      this.barTarget.style.width = `${pct}%`
    }
    if (this.hasCountdownTarget) {
      this.countdownTarget.textContent = remaining > 0
        ? `Tiempo estimado restante: ${remaining}s`
        : "Finalizando procesamiento del extracto..."
    }
  }
}
