import { describe, it, expect } from "vitest";
import { withUnit } from "../src/amount";

describe("amount units", () => {
  it("appends a unit and swaps it on a second tap", () => {
    expect(withUnit("2", "kg")).toBe("2 kg");
    expect(withUnit("2 kg", "g")).toBe("2 g");
    expect(withUnit("1,5kg", "l")).toBe("1,5 l");
    expect(withUnit("3 Stück", "Pck.")).toBe("3 Pck.");
    expect(withUnit("3 pack", "pcs")).toBe("3 pcs");
    expect(withUnit("", "ml")).toBe("ml");
    expect(withUnit("1 Bund", "kg")).toBe("1 Bund kg");
    expect(withUnit("1 Bündel", "kg")).toBe("1 Bündel kg");
    expect(withUnit("kg", "g")).toBe("g");
    expect(withUnit("2", "Glas")).toBe("2 Glas");
    expect(withUnit("2 Glas", "Flasche")).toBe("2 Flasche");
    expect(withUnit("1 jar", "bottle")).toBe("1 bottle");
    expect(withUnit("3 Flasche", "Stück")).toBe("3 Stück");
  });
});
