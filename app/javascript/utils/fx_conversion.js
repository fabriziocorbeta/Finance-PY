export const LOW_UNIT_CURRENCIES = new Set([
  "PYG",
  "ARS",
  "CLP",
  "COP",
  "UYU",
  "VES",
  "JPY",
  "KRW",
  "VND",
  "IDR",
  "CRC",
  "HUF"
]);

/**
 * Returns true when displaying `1 <toCurrency> = X <fromCurrency>` (division mode)
 * is more natural than `1 <fromCurrency> = X <toCurrency>` (multiplication mode),
 * e.g. PYG -> USD where 1 PYG = 0.000156 USD is tiny vs 1 USD = 6393.41 PYG.
 */
export function shouldDefaultInverseRate(fromCurrency, toCurrency, fetchedRate = null) {
  const from = String(fromCurrency || "").trim().toUpperCase();
  const to = String(toCurrency || "").trim().toUpperCase();
  if (!from || !to || from === to) return false;

  if (fetchedRate !== null && fetchedRate !== undefined && fetchedRate !== "") {
    const parsed = Number.parseFloat(fetchedRate);
    if (Number.isFinite(parsed) && parsed > 0) {
      return parsed < 0.05;
    }
  }

  return LOW_UNIT_CURRENCIES.has(from) && !LOW_UNIT_CURRENCIES.has(to);
}

/**
 * Converts a user-entered rate into the canonical source -> destination multiplier
 * stored on `exchange_rate` by the backend (`amount_dst = amount_src * canonicalRate`).
 */
export function toCanonicalMultiplier(inputRate, isInverse) {
  const parsed = Number.parseFloat(inputRate);
  if (!Number.isFinite(parsed) || parsed <= 0) return null;
  return isInverse ? 1 / parsed : parsed;
}

/**
 * Formats an inverse market quote cleanly for display (e.g. `1 / 0.000156272713` -> `"6399.07"`).
 */
export function formatInverseQuote(canonicalRate) {
  const parsed = Number.parseFloat(canonicalRate);
  if (!Number.isFinite(parsed) || parsed <= 0) return "";
  const quote = 1 / parsed;
  if (quote >= 10) {
    return quote.toFixed(2);
  }
  return trimDecimals(quote.toFixed(6), 2);
}

/**
 * Computes destination amount given source amount and the user-visible rate.
 */
export function computeDestinationAmount(sourceAmount, inputRate, isInverse) {
  const amount = Number.parseFloat(sourceAmount);
  const rate = Number.parseFloat(inputRate);
  if (!Number.isFinite(amount) || !Number.isFinite(rate) || rate <= 0 || amount === 0) {
    return null;
  }
  return isInverse ? amount / rate : amount * rate;
}

export function trimDecimals(decimalString, minDecimals = 2) {
  const [intPart, decPart = ""] = String(decimalString).split(".");
  const trimmed = decPart.replace(/0+$/, "");
  return `${intPart}.${trimmed.padEnd(minDecimals, "0")}`;
}
