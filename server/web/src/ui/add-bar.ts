import type { Controller } from "../controller";
import type { SessionImages } from "../image-cache";
import { suggestWords } from "../suggestions";
import { UNITS, MAX_AMOUNT, withUnit } from "../amount";
import { el, button, text, iconButton, icon } from "./dom";
import { itemDialog } from "./dialogs";
import { emojiButton } from "./emoji-picker";

export interface AddBar {
  node: HTMLElement;
  /** Called on every redraw: enables the buttons and refreshes suggestions. */
  update(): void;
}

function input(id: string, placeholder: string, max: number) {
  const i = el("input", id);
  i.id = id;
  i.maxLength = max;
  i.placeholder = placeholder;
  i.autocomplete = "off";
  return i;
}

function hiddenLabel(target: HTMLInputElement, caption: string) {
  const label = el("label", "visually-hidden", caption);
  label.htmlFor = target.id;
  return label;
}

/** Input row above the list: text, amount, add. Photos open the dialog.
 * The page keeps one bar and moves it into each redraw, so typed text,
 * cursor and focus survive the redraws that every change causes. */
export function addBar(c: Controller, images: () => SessionImages): AddBar {
  const value = input("add-text", text(c, "what"), 4000);
  const amount = input("add-amount", text(c, "amountShort"), MAX_AMOUNT);
  amount.inputMode = "decimal";
  const submit = el("button", "button accent add-submit");
  submit.type = "submit";
  submit.append(icon("plus", 18), el("span", "", text(c, "add")));
  const photo = iconButton("photo", text(c, "addPhoto"), () => {
    void itemDialog(c, images());
  });
  const form = el(
    "form",
    "add-bar",
    hiddenLabel(value, text(c, "what")),
    value,
    emojiButton(c, value),
    hiddenLabel(amount, text(c, "amount")),
    amount,
    photo,
    submit,
  );
  const units = el("div", "suggestions add-units");
  for (const unit of UNITS[c.prefs.language])
    units.append(
      button(
        unit,
        () => {
          amount.value = withUnit(amount.value, unit);
          amount.focus();
        },
        "chip",
      ),
    );
  const suggestions = el("div", "suggestions");
  let busy = false;
  const refresh = () => {
    suggestions.replaceChildren();
    for (const word of suggestWords(value.value, c.words))
      suggestions.append(
        button(
          word.emoji + " " + word.word,
          () => {
            const t = value.value;
            const cut = Math.max(
              t.lastIndexOf(","),
              t.lastIndexOf(";"),
              t.lastIndexOf("\n"),
            );
            value.value =
              t.slice(0, cut + 1) + (cut >= 0 ? " " : "") + word.word;
            form.requestSubmit();
          },
          "chip",
        ),
      );
    // Unit chips while the amount is being typed (or has a value).
    units.hidden =
      !amount.value &&
      document.activeElement !== amount &&
      !units.contains(document.activeElement);
  };
  value.addEventListener("input", refresh);
  amount.addEventListener("input", refresh);
  amount.addEventListener("focus", refresh);
  form.addEventListener("focusout", () => setTimeout(refresh, 0));
  const update = () => {
    const off = busy || c.busy || !c.data || !navigator.onLine;
    submit.disabled = photo.disabled = off;
    refresh();
  };
  form.addEventListener("submit", async (e) => {
    e.preventDefault();
    if (!value.value.trim() || submit.disabled) return;
    busy = true;
    update();
    try {
      if (await c.add(value.value, amount.value)) {
        value.value = amount.value = "";
      }
    } finally {
      busy = false;
      update();
      value.focus();
    }
  });
  update();
  return { node: el("section", "add-area", form, units, suggestions), update };
}
