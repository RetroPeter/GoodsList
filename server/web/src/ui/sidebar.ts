import type { Controller } from "../controller";
import { el, button, text, icon, type IconName } from "./dom";
import { createList, joinList, settings } from "./dialogs";
import { privacy } from "./privacy";
import { cloudButton } from "./cloud";

/** Logo with the small "shopping list" line above the name. */
export function brand(c: Controller, cls: string): HTMLElement {
  const logo = el("img", "brand-logo");
  logo.src = new URL("logo.svg", c.base).href;
  logo.alt = "";
  return el(
    "div",
    "brand " + cls,
    logo,
    el(
      "div",
      "brand-name",
      el("span", "brand-tagline", text(c, "tagline")),
      el("span", "brand-title", "GoodsList"),
    ),
  );
}

function sideButton(name: IconName, label: string, action: () => unknown) {
  const b = button("", action, "side-button");
  b.append(icon(name, 18), el("span", "", label));
  return b;
}

/** Left column: all lists, new and join, settings and privacy. In narrow
 * windows it is the drop-down menu; `picked` closes it after a choice. */
export function sidebar(
  c: Controller,
  open: boolean,
  picked: () => void,
): HTMLElement {
  const pick = (fn: () => unknown) => () => {
    picked();
    return fn();
  };
  const lists = el("ul", "side-lists");
  for (const m of c.prefs.memberships) {
    const active = m.code === c.prefs.activeCode;
    const b = button(
      "",
      pick(() => void c.activate(m.code)),
      "side-list",
    );
    b.dataset.code = m.code;
    b.append(el("span", "side-list-name", m.name));
    const open =
      active && c.data ? c.data.items.filter((i) => !i.done).length : null;
    if (open !== null) b.append(el("span", "side-count", String(open)));
    if (active) b.setAttribute("aria-current", "true");
    lists.append(el("li", "", b));
  }
  const nav = el(
    "nav",
    "sidebar" + (open ? " open" : ""),
    brand(c, "side-brand"),
  );
  nav.id = "side-nav";
  nav.setAttribute("aria-label", text(c, "myLists"));
  if (c.prefs.memberships.length)
    nav.append(el("h2", "side-heading", text(c, "myLists")), lists);
  nav.append(
    el(
      "div",
      "side-actions",
      sideButton(
        "plus",
        text(c, "newList"),
        pick(() => createList(c)),
      ),
      sideButton(
        "link",
        text(c, "join"),
        pick(() => joinList(c)),
      ),
    ),
  );
  const footer = el(
    "div",
    "side-footer",
    sideButton(
      "settings",
      text(c, "settings"),
      pick(() => settings(c)),
    ),
  );
  if (c.info?.privacy)
    footer.append(
      sideButton(
        "privacy",
        text(c, "privacy"),
        pick(() => privacy(c)),
      ),
    );
  nav.append(footer);
  return nav;
}

/** Narrow windows: logo and the open list's name, which opens the menu. */
export function menuBar(
  c: Controller,
  open: boolean,
  toggle: () => void,
): HTMLElement {
  const logo = el("img", "brand-logo");
  logo.src = new URL("logo.svg", c.base).href;
  logo.alt = "GoodsList";
  const name =
    c.prefs.memberships.find((m) => m.code === c.prefs.activeCode)?.name ??
    text(c, "myLists");
  const toggleButton = button("", toggle, "menu-toggle");
  toggleButton.append(el("span", "menu-title", name), icon("chevron", 20));
  toggleButton.setAttribute("aria-expanded", String(open));
  toggleButton.setAttribute("aria-controls", "side-nav");
  const bar = el("header", "menu-bar", logo, toggleButton);
  if (c.prefs.activeCode) bar.append(cloudButton(c, "narrow-only"));
  return bar;
}
