// The fixed UI strings, generated from the core's `words.rs`. Regenerate with
//   cargo run -q -p annote-core --example words_json > windows/ui/src/words.json
// Never type a UI string in a component: add it to `words.rs` instead, so the word budgets stay in one place.
import data from "./words.json";

const strings = data.strings as Record<string, string>;
const templates = data.templates as Record<string, string>;

/** A fixed string by its core name, e.g. `w("save")`. Throws on an unknown name so a typo shows up in tests. */
export function w(name: string): string {
  const s = strings[name];
  if (s === undefined) throw new Error(`Unknown word: ${name}`);
  return s;
}

/** A string with holes, filled in order: `t("saved_to", "Weekly")` gives "Saved to Weekly", `t("lib.date_range", "Dec 1", "Dec 8")` gives "Dec 1 to Dec 8". */
export function t(name: string, ...fills: Array<string | number>): string {
  const s = templates[name];
  if (s === undefined) throw new Error(`Unknown template: ${name}`);
  let i = 0;
  return s.replace(/\{\}/g, () => String(fills[i++] ?? ""));
}

/** "1 item" or "5 items", from the core's two forms. */
export function itemCount(n: number): string {
  return n === 1 ? t("lib.item_count_one") : t("lib.item_count_many", n);
}

export const allStrings: Record<string, string> = strings;
export const allTemplates: Record<string, string> = templates;
