import QRCode from "qrcode";
import type { Controller } from "../controller";
import {
  makeAppLink,
  makeAppBundleLink,
  safeHttp,
  formatCode,
  normalizeBundle,
} from "../links";
import { shareErrorText, type Key } from "../i18n";
import { el, button, dialog, text, notify } from "./dom";

const MAX_LISTS = 20;

export function share(c: Controller, mode: "share" | "code" = "share") {
  if (mode === "code") return showCode(c);
  const candidates = c.shareCandidates();
  if (!candidates.length) return;
  c.clearShareCache();
  const d = dialog(c, text(c, "share"));
  d.node.classList.add("share");
  const picks = new Map(candidates.map((m, i) => [m.code, i < MAX_LISTS]));
  const box = el(
    "fieldset",
    "share-lists",
    el("legend", "", text(c, "shareLists")),
  );
  const hint = el("p", "muted");
  hint.setAttribute("aria-live", "polite");
  const qr = el("canvas", "qr");
  qr.setAttribute("role", "img");
  qr.setAttribute("aria-label", text(c, "qr"));
  const qrBox = el("div", "share-qr", qr);
  const link = copyField(c, "shareLink", "copyLink");
  const code = copyField(c, "code", "copyCode");
  const card = el(
    "div",
    "share-card",
    qrBox,
    el("div", "share-fields", link.row, code.row),
  );
  const note = el("p", "muted");
  const error = el("p", "error");
  error.setAttribute("role", "alert");
  const native = el("a", "about-link", text(c, "openApp"));
  // The resolved link and the codes it was made for. Share uses it
  // synchronously, so the share sheet runs within the click's user
  // activation; without one it requests the link again first.
  let ready: { codes: string[]; link: string } | null = null;
  const send = button(text(c, "share"), async () => {
    if (!ready) return void draw();
    const names = ready.codes.map(
      (code) => candidates.find((m) => m.code === code)!.name,
    );
    try {
      await navigator.share({
        title: "GoodsList",
        text:
          names.length === 1
            ? text(c, "shareBody") + " „" + names[0] + "“"
            : text(c, "shareListsBody") + ": " + names.join(", "),
        url: ready.link,
      });
    } catch {
      /* Cancel leaves copy controls available. */
    }
  });
  for (const m of candidates) {
    const input = el("input");
    input.type = "checkbox";
    input.checked = picks.get(m.code)!;
    input.addEventListener("change", () => {
      picks.set(m.code, input.checked);
      void draw();
    });
    box.append(el("label", "share-chip", input, el("span", "", m.name)));
  }
  const selected = () =>
    candidates.map((m) => m.code).filter((code) => picks.get(code));
  const pending = new Map<string, Promise<string>>();
  const linkFor = (codes: string[]) => {
    const key = codes.join(",");
    let p = pending.get(key);
    if (!p) {
      p = c.shareLink(codes).finally(() => pending.delete(key));
      pending.set(key, p);
    }
    return p;
  };
  let request = 0;
  async function draw() {
    const codes = selected();
    for (const input of box.querySelectorAll<HTMLInputElement>("input"))
      input.disabled = !input.checked && codes.length >= MAX_LISTS;
    hint.textContent = !codes.length
      ? text(c, "shareNone")
      : candidates.length > MAX_LISTS && codes.length >= MAX_LISTS
        ? text(c, "shareMax")
        : "";
    ready = null;
    send.disabled = true;
    native.hidden = card.hidden = true;
    error.textContent = note.textContent = "";
    const mine = ++request;
    if (!codes.length || codes.length > MAX_LISTS) return;
    card.hidden = false;
    card.setAttribute("aria-busy", "true");
    link.set(null);
    code.set(null);
    let url: string;
    try {
      url = await linkFor(codes);
    } catch (e) {
      if (mine !== request) return;
      card.hidden = true;
      error.textContent = shareErrorText(c.prefs.language, e);
      return;
    } finally {
      if (mine === request) card.removeAttribute("aria-busy");
    }
    if (mine !== request) return;
    ready = { codes, link: url };
    send.disabled = false;
    link.set(url);
    // A typed code joins one list; a bundle exists only as a link.
    code.row.hidden = codes.length > 1;
    if (codes.length === 1) code.set(formatCode(codes[0]));
    note.textContent = text(
      c,
      codes.length > 1 ? "joinBodyBundle" : "joinBody",
    );
    const api = safeHttp(c.info?.api_url ?? null) ?? c.base;
    native.href =
      codes.length > 1
        ? makeAppBundleLink(api, normalizeBundle(new URL(url).hash.slice(1))!)
        : makeAppLink(api, codes[0]);
    native.hidden = false;
    void QRCode.toCanvas(qr, url, {
      width: 220,
      margin: 1,
      errorCorrectionLevel: "M",
      color: { dark: "#16324f", light: "#ffffff" },
    }).catch(() => (error.textContent = text(c, "http_error")));
  }
  d.body.append(box, hint, card, error, note);
  d.actions.append(native);
  if ("share" in navigator) d.actions.append(send);
  d.actions.append(button(text(c, "close"), d.close));
  void draw();
}

/** A read-only value with its own copy button; the label names it for
 * screen readers and tests, the button says what it copies. */
function copyField(c: Controller, label: Key, action: Key) {
  const input = el("input", "share-value");
  input.readOnly = true;
  input.setAttribute("aria-label", text(c, label));
  const copy = button(text(c, "copy"), async () => {
    try {
      await navigator.clipboard.writeText(input.value);
      notify(c, "copied");
    } catch {
      input.focus();
      input.select();
    }
  });
  copy.setAttribute("aria-label", text(c, action));
  const row = el(
    "div",
    "share-field",
    el("span", "share-label", text(c, label)),
    el("div", "share-input", input, copy),
  );
  return {
    row,
    set(value: string | null) {
      input.value = value ?? "";
      copy.disabled = value === null;
    },
  };
}

function showCode(c: Controller) {
  const code = c.prefs.activeCode;
  if (!code) return;
  const d = dialog(c, text(c, "code"));
  const area = el("textarea", "share-link");
  area.readOnly = true;
  area.value = formatCode(code);
  area.setAttribute("aria-label", text(c, "code"));
  d.body.append(el("p", "", text(c, "joinBody")), area);
  d.actions.append(
    button(text(c, "copy"), async () => {
      try {
        await navigator.clipboard.writeText(area.value);
        notify(c, "copied");
      } catch {
        area.focus();
        area.select();
      }
    }),
    button(text(c, "close"), d.close),
  );
}
