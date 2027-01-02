import type { Controller } from "../controller";
import {
  APPEARANCES,
  TEXT_SIZES,
  type Appearance,
  type Language,
  type TextSize,
} from "../model";
import type { Key } from "../i18n";
import { el, button, text } from "./dom";

const APPEARANCE_LABEL: Record<Appearance, Key> = {
  system: "appearanceSystem",
  light: "appearanceLight",
  dark: "appearanceDark",
};

/** Row of buttons where exactly one is pressed. */
export function segmented<T extends string>(
  label: string,
  options: [T, string][],
  current: T,
  pick: (value: T) => void,
): HTMLElement {
  const group = el("div", "segmented");
  group.setAttribute("role", "group");
  group.setAttribute("aria-label", label);
  for (const [value, caption] of options) {
    const b = button(caption, () => pick(value), "segment");
    b.setAttribute("aria-pressed", String(value === current));
    group.append(b);
  }
  return group;
}

/** Appearance (system, light, dark) and language, as on the sign-in screen.
 * Keeps itself current while shown (it also sits in the settings dialog). */
export function lookControls(c: Controller): HTMLElement {
  const box = el("div", "look-controls");
  const render = () =>
    box.replaceChildren(
      segmented(
        text(c, "appearance"),
        APPEARANCES.map((a) => [a, text(c, APPEARANCE_LABEL[a])]),
        c.prefs.appearance,
        (appearance) => c.look({ appearance }),
      ),
      segmented<Language>(
        text(c, "language"),
        [
          ["de", "DE"],
          ["en", "EN"],
        ],
        c.prefs.language,
        (language) => c.look({ language }),
      ),
    );
  keepCurrent(c, box, render);
  return box;
}

/** Redraws the box on every change. It is called while building the page,
 * so the box is in the document before the next change; once it has left
 * the document it stops listening. */
function keepCurrent(c: Controller, box: HTMLElement, render: () => void) {
  render();
  const unsubscribe = c.subscribe(() => {
    if (box.isConnected) render();
    else unsubscribe();
  });
}

const TEXT_SIZE_LABEL: Record<TextSize, Key> = {
  large: "textLarge",
  larger: "textLarger",
  huge: "textHuge",
};

/** Switch for large text; switched on, it offers the three sizes. */
export function textSizeControls(c: Controller): HTMLElement {
  const box = el("div", "text-size");
  keepCurrent(c, box, () => {
    // The redraw replaces the switch: a keyboard user stays on it.
    const focused = box.contains(document.activeElement);
    const toggle = el("input", "switch");
    toggle.type = "checkbox";
    toggle.setAttribute("role", "switch");
    toggle.checked = c.prefs.largeText;
    toggle.addEventListener("change", () =>
      c.look({ largeText: toggle.checked }),
    );
    box.replaceChildren(
      el(
        "label",
        "switch-row",
        el(
          "span",
          "",
          el("strong", "", text(c, "largeText")),
          el("small", "muted", text(c, "largeTextHint")),
        ),
        toggle,
      ),
      c.prefs.largeText
        ? segmented(
            text(c, "largeText"),
            TEXT_SIZES.map((size) => [size, text(c, TEXT_SIZE_LABEL[size])]),
            c.prefs.textSize,
            (textSize) => c.look({ textSize }),
          )
        : "",
    );
    if (focused) toggle.focus();
  });
  return box;
}

/** Puts the chosen look on the page; "system" leaves it to the browser. */
export function applyLook(c: Controller) {
  const root = document.documentElement;
  root.lang = c.prefs.language;
  if (c.prefs.appearance === "system") delete root.dataset.theme;
  else root.dataset.theme = c.prefs.appearance;
  if (c.prefs.largeText) root.dataset.text = c.prefs.textSize;
  else delete root.dataset.text;
  const dark =
    c.prefs.appearance === "dark" ||
    (c.prefs.appearance === "system" &&
      matchMedia("(prefers-color-scheme: dark)").matches);
  document
    .querySelector('meta[name="theme-color"]')
    ?.setAttribute("content", dark ? "#0F1A28" : "#F8F4EA");
}
