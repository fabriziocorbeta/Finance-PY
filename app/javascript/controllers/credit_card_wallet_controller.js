import { Controller } from "@hotwired/stimulus";

export default class extends Controller {
  static targets = [
    "previewCard",
    "previewBankLogo",
    "previewBankName",
    "previewCardName",
    "previewNetwork",
    "previewLastFour",
    "previewChip",
    "previewUsageBadge",
    "previewUsageLabel",
    "issuerInput",
    "networkInput",
    "themeInput",
    "chipInput",
    "usageLabelInput",
    "usageTypeInput",
    "lastFourInput",
    "nameInput",
    "installmentFormPanel",
    "installmentTrigger",
  ];

  static values = {
    bankLogos: { type: Object, default: {} },
    bankNames: { type: Object, default: {} },
    bankGradients: { type: Object, default: {} },
    themeGradients: { type: Object, default: {} },
  };

  connect() {
    this.externalInputs = [];
    this.#bindExternalAccountInputs();

    if (this.hasPreviewCardTarget) {
      this.updatePreview();
    }
  }

  disconnect() {
    this.externalInputs.forEach((input) => {
      input.removeEventListener("input", this.handleExternalInput);
    });
    this.externalInputs = [];
  }

  handleExternalInput = () => {
    this.updatePreview();
  };

  updatePreview() {
    const issuerCode = this.hasIssuerInputTarget
      ? this.issuerInputTarget.value || "custom"
      : "custom";
    const themeCode = this.hasThemeInputTarget ? this.themeInputTarget.value : "";

    if (this.hasPreviewCardTarget) {
      const gradient =
        (themeCode &&
          themeCode !== "issuer" &&
          themeCode !== "issuer_default" &&
          this.themeGradientsValue[themeCode]) ||
        this.bankGradientsValue[issuerCode] ||
        "linear-gradient(135deg, #334155 0%, #0F172A 100%)";
      this.previewCardTarget.style.background = gradient;
    }

    if (this.hasPreviewBankLogoTarget && this.bankLogosValue[issuerCode]) {
      this.previewBankLogoTarget.src = this.bankLogosValue[issuerCode];
      this.previewBankLogoTarget.alt = this.bankNamesValue[issuerCode] || issuerCode;
    }

    if (this.hasPreviewBankNameTarget) {
      this.previewBankNameTarget.textContent =
        this.bankNamesValue[issuerCode] || issuerCode.toUpperCase();
    }

    const nameInput = this.#resolveInput("nameInput");
    if (this.hasPreviewCardNameTarget && nameInput) {
      const name = nameInput.value.trim();
      this.previewCardNameTarget.textContent = name || "Tarjeta de Crédito";
    }

    if (this.hasPreviewNetworkTarget && this.hasNetworkInputTarget) {
      const net = this.networkInputTarget.value || "visa";
      this.previewNetworkTarget.textContent = net.toUpperCase();
    }

    const lastFourInput = this.#resolveInput("lastFourInput");
    if (this.hasPreviewLastFourTarget && lastFourInput) {
      const digits = lastFourInput.value.replace(/\D/g, "").slice(-4);
      this.previewLastFourTarget.textContent = `•••• ${digits || "0000"}`;
    }

    if (this.hasPreviewChipTarget && this.hasChipInputTarget) {
      this.previewChipTarget.classList.toggle("hidden", !this.chipInputTarget.checked);
    }

    if (this.hasPreviewUsageBadgeTarget && this.hasUsageLabelInputTarget) {
      const label = this.usageLabelInputTarget.value.trim();
      if (this.hasPreviewUsageLabelTarget) {
        this.previewUsageLabelTarget.textContent = label;
      } else {
        this.previewUsageBadgeTarget.textContent = label;
      }
      this.previewUsageBadgeTarget.classList.toggle("hidden", label.length === 0);
    }
  }

  toggleInstallmentForm(event) {
    if (event) event.preventDefault();
    if (!this.hasInstallmentFormPanelTarget) return;

    const willShow = this.installmentFormPanelTarget.classList.contains("hidden");
    this.installmentFormPanelTarget.classList.toggle("hidden", !willShow);

    if (this.hasInstallmentTriggerTarget) {
      this.installmentTriggerTarget.setAttribute("aria-expanded", String(willShow));
    }

    if (willShow) {
      const firstInput = this.installmentFormPanelTarget.querySelector(
        "input:not([type='hidden']), select",
      );
      if (firstInput) firstInput.focus();
    }
  }

  #resolveInput(targetName) {
    const hasMethod = `has${targetName.charAt(0).toUpperCase()}${targetName.slice(1)}Target`;
    if (this[hasMethod]) {
      return this[`${targetName}Target`];
    }

    const form = this.element.closest("form");
    return form ? form.querySelector(`[data-credit-card-wallet-target="${targetName}"]`) : null;
  }

  #bindExternalAccountInputs() {
    const form = this.element.closest("form");
    if (!form) return;

    ["nameInput", "lastFourInput"].forEach((targetName) => {
      const hasMethod = `has${targetName.charAt(0).toUpperCase()}${targetName.slice(1)}Target`;
      if (this[hasMethod]) return;

      const input = form.querySelector(`[data-credit-card-wallet-target="${targetName}"]`);
      if (input) {
        input.addEventListener("input", this.handleExternalInput);
        this.externalInputs.push(input);
      }
    });
  }
}
