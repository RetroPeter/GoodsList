import type { Controller } from "../controller";
import { el, dialog, text } from "./dom";
import { privacy } from "./privacy";

const REPO = "https://github.com/RetroPeter/GoodsList";

function link(label: string, href: string, cls = "button outline") {
  const a = el("a", cls, label);
  a.href = href;
  a.target = "_blank";
  a.rel = "noopener";
  return a;
}

/** Version, author, support, licence, source and privacy, as in Codex Culinarium. */
export function about(c: Controller) {
  const d = dialog(c, text(c, "about"));
  const logo = el("img", "about-logo");
  logo.src = new URL("logo.svg", c.base).href;
  logo.alt = "";
  const head = el(
    "div",
    "about-head",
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
  head.append(el("span", "muted", "© 2026 Peter Schäfer (RetroPeter)"));
  const links = el(
    "div",
    "about-links",
    link(text(c, "aboutSource"), REPO),
    link(text(c, "aboutReport"), REPO + "/issues"),
    link(text(c, "licenses"), REPO + "/blob/main/THIRD_PARTY_NOTICES.md"),
  );
  if (c.info?.privacy) {
    const b = el("button", "button outline", text(c, "privacy"));
    b.type = "button";
    b.addEventListener("click", () => {
      d.close();
      privacy(c);
    });
    links.append(b);
  }
  d.body.append(
    head,
    el("p", "about-text", text(c, "aboutCoffee")),
    el(
      "div",
      "about-center",
      link(
        "Buy me a coffee",
        "https://www.buymeacoffee.com/RetroPeter",
        "button accent about-coffee",
      ),
    ),
    el("p", "about-text", text(c, "aboutLicence")),
    links,
  );
}
