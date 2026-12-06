import { Controller } from "@hotwired/stimulus";
import { CurrenciesService } from "services/currencies_service";
import parseLocaleFloat from "utils/parse_locale_float";

// Connects to data-controller="money-field"
// when currency select change, update the input value with the correct placeholder and step
export default class extends Controller {
  static targets = ["amount", "currency", "symbol"];
  static values = {
    precision: Number,
    step: String,
    currencies: Object,
  };

  requestSequence = 0;

  connect() {
    if (this.hasCurrencyTarget && this.currencyTarget.value) {
      this.applyCurrencyMetadata(this.currencyTarget.value, {
        reformatAmount: false,
      });
    }
  }

  handleCurrencyChange(e) {
    const selectedCurrency = e.target.value;
    this.updateAmount(selectedCurrency);
  }

  updateAmount(currency) {
    const requestId = ++this.requestSequence;

    if (this.applyCurrencyMetadata(currency, { reformatAmount: true })) {
      return;
    }

    new CurrenciesService()
      .get(currency)
      .then((currencyData) => {
        if (requestId !== this.requestSequence) return;
        this.applyCurrencyData(currencyData, { reformatAmount: true });
      })
      .catch(() => {
        // Catch prevents Unhandled Promise Rejection for network failures.
        // Silently ignored as they are unactionable by the user.
      });
  }

  applyCurrencyMetadata(currency, { reformatAmount }) {
    const localData = this.currenciesValue?.[currency];
    if (!localData) return false;

    this.applyCurrencyData(localData, { reformatAmount });
    return true;
  }

  applyCurrencyData(currencyData, { reformatAmount }) {
    this.amountTarget.step =
      this.hasStepValue &&
      this.stepValue !== "" &&
      (this.stepValue === "any" || Number.isFinite(Number(this.stepValue)))
        ? this.stepValue
        : currencyData.step;

    if (reformatAmount) {
      const rawValue = this.amountTarget.value.trim();
      if (rawValue !== "") {
        const parsedAmount = parseLocaleFloat(rawValue);
        if (Number.isFinite(parsedAmount)) {
          const precision =
            this.hasPrecisionValue && Number.isInteger(this.precisionValue)
              ? this.precisionValue
              : currencyData.default_precision;
          this.amountTarget.value = parsedAmount.toFixed(precision);
        }
      }
    }

    if (this.hasSymbolTarget) {
      this.symbolTarget.innerText = currencyData.symbol;
    }
  }
}
