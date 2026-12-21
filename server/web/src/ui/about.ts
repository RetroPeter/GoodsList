import type { Controller } from "../controller";
import { el, dialog, text, materialIcon } from "./dom";
import { privacy } from "./privacy";

const REPO = "https://github.com/RetroPeter/GoodsList";

function link(label: string, href: string, cls = "about-link") {
  const a = el("a", cls, label);
  a.href = href;
  a.target = "_blank";
  a.rel = "noopener";
  return a;
}

/** Version, author, support, licence, source and privacy, centered and in
 * the same sections as in Codex Culinarium. */
export function about(c: Controller) {
  const d = dialog(c, text(c, "about"));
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
  const notice = el("div", "about-section");
  notice.append(
    el("h3", "", text(c, "privacy")),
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
  d.body.append(
    head,
    el("div", "about-section", el("p", "", text(c, "aboutCoffee")), coffee),
    el(
      "div",
      "about-section",
      el("p", "", text(c, "aboutLicence")),
      el(
        "div",
        "about-links",
        link(text(c, "aboutSource"), REPO),
        link(text(c, "aboutReport"), REPO + "/issues"),
        link(text(c, "licenses"), REPO + "/blob/main/THIRD_PARTY_NOTICES.md"),
      ),
    ),
    notice,
  );
}
