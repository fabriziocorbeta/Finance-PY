import { describe, it } from "node:test";
import assert from "node:assert/strict";
import {
  computeDestinationAmount,
  formatInverseQuote,
  shouldDefaultInverseRate,
  toCanonicalMultiplier
} from "../../app/javascript/utils/fx_conversion.js";

describe("fx_conversion", () => {
  it("defaults to inverse mode for PYG -> USD", () => {
    assert.equal(shouldDefaultInverseRate("PYG", "USD", "0.000156272713"), true);
    assert.equal(shouldDefaultInverseRate("PYG", "USD", null), true);
  });

  it("keeps direct mode for USD -> EUR and USD -> PYG", () => {
    assert.equal(shouldDefaultInverseRate("USD", "EUR", "0.92"), false);
    assert.equal(shouldDefaultInverseRate("USD", "PYG", "6399.06982421875"), false);
  });

  it("formats PYG -> USD fetched canonical rate as readable USD/PYG quote", () => {
    assert.equal(formatInverseQuote("0.000156272713"), "6399.07");
  });

  it("computes destination USD from PYG divided by typed PYG/USD rate", () => {
    const dest = computeDestinationAmount("380000", "6393.41", true);
    assert.ok(dest !== null);
    assert.equal(dest.toFixed(2), "59.44");

    const canonical = toCanonicalMultiplier("6393.41", true);
    assert.ok(canonical !== null);
    assert.equal((380000 * canonical).toFixed(2), "59.44");
  });

  it("computes direct multiplication when not inverse", () => {
    const dest = computeDestinationAmount("100", "0.92", false);
    assert.equal(dest.toFixed(2), "92.00");
    assert.equal(toCanonicalMultiplier("0.92", false), 0.92);
  });
});
