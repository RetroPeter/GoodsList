import type { Controller } from "../controller";
import { translate, type Key, errorText } from "../i18n";
export type Child = Node | string | null | undefined | false;
export function el<K extends keyof HTMLElementTagNameMap>(
  tag: K,
  cls = "",
  ...children: Child[]
): HTMLElementTagNameMap[K] {
  const node = document.createElement(tag);
  node.className = cls;
  for (const child of children)
    if (child !== null && child !== undefined && child !== false)
      node.append(child);
  return node;
}
export const text = (c: Controller, key: Key) =>
  translate(c.prefs.language, key);
export function button(
  label: string,
  action: () => unknown,
  cls = "button",
): HTMLButtonElement {
  const b = el("button", cls, label);
  b.type = "button";
  b.addEventListener("click", () => void action());
  return b;
}
const ICONS = {
  trash: "M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13",
  edit: "M4 20l1-4L16 5l3 3L8 19l-4 1z",
  grip: "M5 9h14M5 15h14",
  close: "M6 6l12 12M18 6L6 18",
  more: "M5 12h.01M12 12h.01M19 12h.01",
  plus: "M12 5v14M5 12h14",
  chevron: "M6 9l6 6 6-6",
  share:
    "M15.8 6.3 8.2 10.8M8.2 13.2l7.6 4.5M20.5 5a2.5 2.5 0 1 1-5 0 2.5 2.5 0 0 1 5 0zM8.5 12a2.5 2.5 0 1 1-5 0 2.5 2.5 0 0 1 5 0zM20.5 19a2.5 2.5 0 1 1-5 0 2.5 2.5 0 0 1 5 0z",
  photo:
    "M6 5h12a3 3 0 0 1 3 3v8a3 3 0 0 1-3 3H6a3 3 0 0 1-3-3V8a3 3 0 0 1 3-3zM4 17l5-4 4 3 3-2 4 3M10.6 10a1.6 1.6 0 1 1-3.2 0 1.6 1.6 0 0 1 3.2 0z",
  refresh: "M20 11a8 8 0 1 0-2.3 5.7M20 4v7h-7",
  link: "M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1",
  settings:
    "M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM12 2v3M12 19v3M4.2 4.2l2.1 2.1M17.7 17.7l2.1 2.1M2 12h3M19 12h3M4.2 19.8l2.1-2.1M17.7 6.3l2.1-2.1",
  privacy: "M12 3l8 3v6c0 5-3.5 8-8 9-4.5-1-8-4-8-9V6l8-3z",
  emoji:
    "M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM8.5 14.5s1.3 1.5 3.5 1.5 3.5-1.5 3.5-1.5M9 9.5h.01M15 9.5h.01",
} as const;
export type IconName = keyof typeof ICONS;
/** Cloud states, the Material Icons (Apache-2.0) that Codex Culinarium uses. */
const CLOUDS = {
  done: "M19.35 10.04A7.49 7.49 0 0 0 12 4C9.11 4 6.6 5.64 5.35 8.04A5.994 5.994 0 0 0 0 14c0 3.31 2.69 6 6 6h13c2.76 0 5-2.24 5-5 0-2.64-2.05-4.78-4.65-4.96zM19 18H6c-2.21 0-4-1.79-4-4 0-2.05 1.53-3.76 3.56-3.97l1.07-.11.5-.95A5.469 5.469 0 0 1 12 6c2.62 0 4.88 1.86 5.39 4.43l.3 1.5 1.53.11A2.98 2.98 0 0 1 22 15c0 1.65-1.35 3-3 3zm-9-3.82-2.09-2.09L6.5 13.5 10 17l6.01-6.01-1.41-1.41z",
  sync: "M21.5 14.98c-.02 0-.03 0-.05.01A3.49 3.49 0 0 0 18 12c-1.4 0-2.6.83-3.16 2.02A2.988 2.988 0 0 0 12 17c0 1.66 1.34 3 3 3l6.5-.02a2.5 2.5 0 0 0 0-5zm.01 3.02H15c-.55 0-1-.45-1-1s.45-1 1-1h1.25v-.25c0-.97.78-1.75 1.75-1.75s1.75.78 1.75 1.75V17h1.76c.28 0 .5.22.5.5-.01.27-.23.5-.5.5zM10 4.26v2.09C7.67 7.18 6 9.39 6 12c0 1.77.78 3.34 2 4.44V14h2v6H4v-2h2.73A7.942 7.942 0 0 1 4 12c0-3.73 2.55-6.85 6-7.74zM20 6h-2.73a7.98 7.98 0 0 1 2.66 5h-2.02c-.23-1.36-.93-2.55-1.91-3.44V10h-2V4h6v2z",
  off: "M24 15c0-2.64-2.05-4.78-4.65-4.96A7.49 7.49 0 0 0 12 4c-1.33 0-2.57.36-3.65.97l1.49 1.49C10.51 6.17 11.23 6 12 6c3.04 0 5.5 2.46 5.5 5.5v.5H19a2.996 2.996 0 0 1 1.79 5.4l1.41 1.41c1.09-.92 1.8-2.27 1.8-3.81zM4.41 3.86 3 5.27l2.77 2.77h-.42A5.994 5.994 0 0 0 0 14c0 3.31 2.69 6 6 6h11.73l2 2 1.41-1.41L4.41 3.86zM6 18c-2.21 0-4-1.79-4-4s1.79-4 4-4h1.73l8 8H6z",
} as const;
export type CloudName = keyof typeof CLOUDS;
export function cloudIcon(name: CloudName, size = 22): SVGSVGElement {
  const ns = "http://www.w3.org/2000/svg";
  const svg = document.createElementNS(ns, "svg");
  svg.setAttribute("viewBox", "0 0 24 24");
  svg.setAttribute("width", String(size));
  svg.setAttribute("height", String(size));
  svg.setAttribute("fill", "currentColor");
  svg.setAttribute("aria-hidden", "true");
  const path = document.createElementNS(ns, "path");
  path.setAttribute("d", CLOUDS[name]);
  svg.append(path);
  return svg;
}
/** Line icon in one stroke weight; follows the text color. */
export function icon(name: IconName, size = 20): SVGSVGElement {
  const ns = "http://www.w3.org/2000/svg";
  const svg = document.createElementNS(ns, "svg");
  for (const [k, v] of Object.entries({
    viewBox: "0 0 24 24",
    width: String(size),
    height: String(size),
    fill: "none",
    stroke: "currentColor",
    "stroke-width": "2",
    "stroke-linecap": "round",
    "stroke-linejoin": "round",
    "aria-hidden": "true",
  }))
    svg.setAttribute(k, v);
  const path = document.createElementNS(ns, "path");
  path.setAttribute("d", ICONS[name]);
  svg.append(path);
  return svg;
}
/** Icon-only button; the label is read by screen readers and shown as tooltip. */
export function iconButton(
  name: IconName,
  label: string,
  action: () => unknown,
  cls = "icon",
): HTMLButtonElement {
  const b = button("", action, cls);
  b.append(icon(name));
  b.setAttribute("aria-label", label);
  b.title = label;
  return b;
}
export function field(
  label: string,
  value = "",
  max = 200,
): { wrap: HTMLElement; input: HTMLInputElement } {
  const input = el("input");
  input.value = value;
  input.maxLength = max;
  const id = "field-" + Math.random().toString(36).slice(2);
  input.id = id;
  const l = el("label", "", label);
  l.htmlFor = id;
  return { wrap: el("div", "field", l, input), input };
}
export function dialog(
  c: Controller,
  title: string,
): {
  node: HTMLDialogElement;
  body: HTMLElement;
  actions: HTMLElement;
  close: () => void;
} {
  const node = el("dialog", "modal");
  node.setAttribute("aria-label", title);
  const body = el("div", "dialog-body");
  const actions = el("div", "dialog-actions");
  const close = () => node.close();
  node.append(
    el(
      "header",
      "dialog-heading",
      el("h2", "", title),
      iconButton(
        "close",
        translate(c.prefs.language, "close"),
        close,
        "icon close",
      ),
    ),
    body,
    actions,
  );
  node.querySelector("button")!.setAttribute("aria-label", text(c, "close"));
  document.body.append(node);
  node.showModal();
  const generation = c.session;
  const unsubscribe = c.subscribe(() => {
    if (c.session !== generation) close();
  });
  node.addEventListener(
    "close",
    () => {
      unsubscribe();
      node.remove();
    },
    { once: true },
  );
  return { node, body, actions, close };
}
export function formDialog(
  c: Controller,
  title: string,
  label: string,
  initial: string,
  submit: (value: string) => Promise<boolean>,
  max = 200,
) {
  const d = dialog(c, title);
  const f = el("form");
  const { wrap, input } = field(label, initial, max);
  input.required = true;
  const error = el("p", "error");
  error.setAttribute("role", "alert");
  const save = el("button", "button primary", text(c, "save"));
  save.type = "submit";
  f.append(
    wrap,
    error,
    el(
      "div",
      "dialog-actions",
      button(text(c, "cancel"), d.close, "button subtle"),
      save,
    ),
  );
  d.body.append(f);
  f.addEventListener("submit", async (e) => {
    e.preventDefault();
    save.disabled = true;
    try {
      if (await submit(input.value.trim())) d.close();
      else error.textContent = errorText(c.prefs.language, c.error);
    } finally {
      save.disabled = false;
    }
  });
  input.focus();
  return { d, input, f };
}
export function confirmation(
  c: Controller,
  title: string,
  body: string,
  action: () => Promise<boolean | void>,
) {
  const d = dialog(c, title);
  d.body.append(el("p", "", body));
  const error = el("p", "error");
  d.body.append(error);
  const ok = button(
    text(c, "continue"),
    async () => {
      ok.disabled = true;
      try {
        const success = await action();
        if (success !== false) d.close();
        else error.textContent = errorText(c.prefs.language, c.error);
      } finally {
        ok.disabled = false;
      }
    },
    "button primary",
  );
  d.actions.append(button(text(c, "cancel"), d.close, "button subtle"), ok);
  return d;
}
export function notify(c: Controller, message: string) {
  c.message = message;
  c.emit();
}
