/** Quick-select units for the amount field, in the order the chips show them. */
export const UNITS = {
  de: ["Stück", "g", "kg", "ml", "l", "Pck.", "Glas", "Flasche"],
  en: ["pcs", "g", "kg", "ml", "l", "pack", "jar", "bottle"],
} as const;

export const MAX_AMOUNT = 20;

// Units of both languages, longest first so "kg" wins over "g"; only
// after a digit or a space, so "1 Bündel" keeps its "l".
const TRAILING_UNIT = new RegExp(
  "(^|[\\d\\s])\\s*(" +
    [...new Set([...UNITS.de, ...UNITS.en])]
      .sort((a, b) => b.length - a.length)
      .map((u) => u.replace(".", "\\."))
      .join("|") +
    ")$",
  "i",
);

/** "2" + kg → "2 kg"; "2 kg" + l → "2 l" (a second unit replaces the first). */
export function withUnit(amount: string, unit: string): string {
  const number = amount.trim().replace(TRAILING_UNIT, "$1").trim();
  return (number ? number + " " + unit : unit).slice(0, MAX_AMOUNT);
}
