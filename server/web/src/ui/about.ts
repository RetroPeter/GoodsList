import type { Controller } from "../controller";
import { el, dialog, text, materialIcon } from "./dom";
import { privacy } from "./privacy";
import type { Key } from "../i18n";

const REPO = "https://github.com/RetroPeter/GoodsList";

function link(label: string, href: string, cls = "about-link") {
  const a = el("a", cls, label);
  a.href = href;
  a.target = "_blank";
  a.rel = "noopener";
  return a;
}

/** Version and author on top, then support, licence and privacy as three
 * cards: side by side in wide windows, stacked in narrow ones. */
export function about(c: Controller) {
  const d = dialog(c, text(c, "about"));
  d.node.classList.add("about");
  const logo = el("img", "about-logo");
  logo.src = new URL("logo.svg", c.base).href;
  logo.alt = "";
  const head = el(
    "div",
    "about-section",
    logo,
    el("span", "about-title", "GoodsList"),
  );
  if (c.info)
    head.append(
      el(
        "span",
        "muted",
        text(c, "version").replace("{version}", c.info.version),
      ),
    );
  head.append(
    el("span", "", "© 2026 Peter Schäfer (RetroPeter)"),
    link("www.RetroPeter.de", "https://www.retropeter.de"),
  );
  const coffee = link(
    "",
    "https://www.buymeacoffee.com/RetroPeter",
    "button about-coffee",
  );
  coffee.append(materialIcon("coffee", 20), el("span", "", "Buy me a coffee"));
  const notice = card(c, "privacy");
  notice.append(
    el("p", "", text(c, "aboutPrivacy1")),
    el("p", "", text(c, "aboutPrivacy2")),
  );
  if (c.info?.privacy) {
    const b = el("button", "about-link", text(c, "serverPrivacy"));
    b.type = "button";
    b.addEventListener("click", () => {
      d.close();
      privacy(c);
    });
    notice.append(b);
  }
  const support = card(c, "aboutSupport");
  support.append(el("p", "", text(c, "aboutCoffee")), coffee);
  const licence = card(c, "aboutFree");
  licence.append(
    el("p", "", text(c, "aboutLicence")),
    el(
      "div",
      "about-links",
      link(text(c, "aboutSource"), REPO),
      link(text(c, "aboutReport"), REPO + "/issues"),
      link(text(c, "licenses"), REPO + "/blob/main/THIRD_PARTY_NOTICES.md"),
    ),
  );
  d.body.append(head, el("div", "about-cards", support, licence, notice));
}

function card(c: Controller, title: Key) {
  return el("section", "about-card", el("h3", "", text(c, title)));
}
