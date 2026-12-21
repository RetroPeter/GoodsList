import type { Controller } from "../controller";
import { el, button, text, field } from "./dom";
import { invitation } from "./dialogs";
import { lookControls } from "./look";
import { privacy } from "./privacy";
import { brand } from "./sidebar";

/** First visit: name, appearance and language, all centered. */
export function welcomePage(c: Controller, onDone: () => void): HTMLElement {
  const name = field(text(c, "name"), "", 40);
  name.input.required = true;
  name.input.setAttribute("autocomplete", "nickname");
  name.wrap.append(el("small", "field-hint", text(c, "nameHint")));
  const go = el("button", "button primary wide", text(c, "continue"));
  go.type = "submit";
  const form = el("form", "welcome-form", name.wrap, go);
  form.addEventListener("submit", (e) => {
    e.preventDefault();
    if (!name.input.value.trim()) return;
    c.settings(name.input.value, c.prefs.language);
    onDone();
  });
  const page = el(
    "main",
    "welcome",
    brand(c, "stacked"),
    el("p", "welcome-text", text(c, "whoAreYou")),
    form,
    invitation(c),
    lookControls(c),
  );
  if (c.info?.privacy)
    page.append(button(text(c, "privacy"), () => privacy(c), "text-button"));
  queueMicrotask(() => name.input.focus());
  return page;
}
