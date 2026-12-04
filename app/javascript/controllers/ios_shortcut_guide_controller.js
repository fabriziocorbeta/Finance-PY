import { Controller } from "@hotwired/stimulus";

export default class extends Controller {
  static targets = ["tab", "panel"];
  static values = {
    activeMode: { type: String, default: "silent" },
    copiedLabel: { type: String, default: "Copiado" },
  };

  connect() {
    this.renderMode(this.activeModeValue || "silent");
  }

  selectMode(event) {
    event.preventDefault();
    const mode = event.currentTarget.dataset.mode;
    if (!mode) return;

    this.activeModeValue = mode;
    this.renderMode(mode);
  }

  renderMode(mode) {
    this.tabTargets.forEach((tab) => {
      const isActive = tab.dataset.mode === mode;
      tab.setAttribute("aria-selected", String(isActive));
      tab.classList.toggle("bg-white", isActive);
      tab.classList.toggle("theme-dark:bg-gray-700", isActive);
      tab.classList.toggle("text-primary", isActive);
      tab.classList.toggle("shadow-sm", isActive);
      tab.classList.toggle("text-secondary", !isActive);
    });

    this.panelTargets.forEach((panel) => {
      const isMatch = panel.dataset.mode === mode;
      panel.classList.toggle("hidden", !isMatch);
    });
  }

  copySnippet(event) {
    event.preventDefault();
    const button = event.currentTarget;
    const targetId = button.dataset.copyTargetId;
    const sourceEl = targetId ? document.getElementById(targetId) : null;
    const text = sourceEl ? sourceEl.textContent.trim() : button.dataset.copyValue;

    if (!text) return;

    navigator.clipboard
      .writeText(text)
      .then(() => {
        const labelEl = button.querySelector("[data-copy-label]") || button;
        const originalText = labelEl.dataset.originalText || labelEl.textContent;
        labelEl.dataset.originalText = originalText;
        labelEl.textContent = this.copiedLabelValue;

        window.setTimeout(() => {
          labelEl.textContent = originalText;
        }, 2000);
      })
      .catch((error) => {
        console.error("Failed to copy snippet:", error);
      });
  }
}
