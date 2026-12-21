import type { Controller } from "../controller";
import { SessionImages } from "../image-cache";
import {
  el,
  button,
  text,
  confirmation,
  formDialog,
  icon,
  iconButton,
  type IconName,
} from "./dom";
import { errorText, type Key } from "../i18n";
import { createList, joinList } from "./dialogs";
import { share } from "./sharing";
import { privacy } from "./privacy";
import { library } from "./library";
import { listView } from "./list";
import { addBar, type AddBar } from "./add-bar";
import { applyLook } from "./look";
import { sidebar, menuBar } from "./sidebar";
import { cloudButton } from "./cloud";
import { welcomePage } from "./welcome";
export function mountApp(root: HTMLElement, c: Controller) {
  let images = new SessionImages(c.client),
    generation = c.session,
    dragging = false,
    privacyShown = false;
  // The notice fades out by itself after 4 seconds.
  let toastTimer: ReturnType<typeof setTimeout> | null = null;
  const TOAST_MS = 4000;
  let update: (() => void) | null = null;
  // Built once and moved into each redraw, so typing is never interrupted.
  let welcome: { node: HTMLElement; language: string } | null = null;
  let bar: (AddBar & { language: string }) | null = null;
  // Narrow windows: the lists sit in a menu under the list name.
  let menuOpen = false;
  const closeMenu = () => {
    menuOpen = false;
    draw();
  };
  function banners(): HTMLElement[] {
    const out: HTMLElement[] = [];
    if (c.storageFailed)
      out.push(el("p", "banner warning", text(c, "storageFailed")));
    if (!navigator.onLine)
      out.push(el("p", "banner warning", text(c, "offline")));
    if (c.error) {
      const error = el(
        "div",
        "banner error",
        el("span", "", errorText(c.prefs.language, c.error)),
        button(text(c, "retry"), () => c.retry(), "button subtle"),
      );
      error.setAttribute("role", "alert");
      out.push(error);
    }
    if (update)
      out.push(
        el(
          "div",
          "banner",
          text(c, "update"),
          button(
            text(c, "updateNow"),
            () => {
              if (document.querySelector("dialog[open]")) {
                window.alert(text(c, "updateDraft"));
                return;
              }
              update!();
            },
            "button subtle",
          ),
        ),
      );
    return out;
  }
  function moreMenu(): HTMLElement {
    const more = el("details", "more-menu");
    const summary = el("summary", "button outline icon-only");
    summary.append(icon("more"));
    summary.setAttribute("aria-label", text(c, "more"));
    summary.title = text(c, "more");
    more.append(summary);
    const menu = el("div", "menu-panel");
    const choices: [Key, () => unknown][] = [
      ["code", () => share(c, "code")],
      [
        "rename",
        () =>
          formDialog(
            c,
            text(c, "rename"),
            text(c, "listName"),
            c.data?.name ?? "",
            (name) => c.rename(name),
            60,
          ),
      ],
      [
        "leave",
        () =>
          confirmation(c, text(c, "leave"), text(c, "leaveBody"), () =>
            c.leave(),
          ),
      ],
      [
        "deleteList",
        () =>
          confirmation(
            c,
            text(c, "deleteList"),
            text(c, "deleteListBody").replace("{name}", c.data?.name ?? ""),
            () => c.deleteList(),
          ),
      ],
    ];
    for (const [key, fn] of choices)
      menu.append(
        button(
          text(c, key),
          () => {
            more.open = false;
            fn();
          },
          "button subtle",
        ),
      );
    more.append(menu);
    return more;
  }
  function listPage(main: HTMLElement) {
    const name =
      c.data?.name ??
      c.prefs.memberships.find((x) => x.code === c.prefs.activeCode)?.name ??
      text(c, "appName");
    const title = el("div", "list-title", el("h1", "", name));
    if (c.data) {
      const open = c.data.items.filter((i) => !i.done).length;
      title.append(
        el(
          "p",
          "list-counts",
          text(c, "counts")
            .replace("{open}", String(open))
            .replace("{done}", String(c.data.items.length - open)),
        ),
      );
    }
    const actions = el("div", "list-actions");
    for (const [key, label, name, fn] of [
      ["share", "share", "share", () => share(c)],
      ["photosShort", "library", "photo", () => library(c, images)],
    ] as [Key, Key, IconName, () => unknown][]) {
      const b = button("", fn, "button outline");
      b.append(icon(name, 16), el("span", "", text(c, key)));
      // The button reads "Fotos", screen readers hear "Gemerkte Fotos".
      if (label !== key) b.setAttribute("aria-label", text(c, label));
      actions.append(b);
    }
    actions.append(cloudButton(c, "wide-only"), moreMenu());
    if (!bar || bar.language !== c.prefs.language)
      bar = { ...addBar(c, () => images), language: c.prefs.language };
    bar.update();
    main.append(
      el("div", "list-heading", title, actions),
      bar.node,
      listView(c, images, (active) => {
        dragging = active;
      }),
    );
  }
  function draw() {
    if (dragging) return;
    // Building the page moves the bar out of the document, which drops the
    // focus: remember it before anything moves and put it back at the end.
    const focused =
      bar && bar.node.contains(document.activeElement)
        ? (document.activeElement as HTMLElement)
        : null;
    if (generation !== c.session) {
      images.dispose();
      images = new SessionImages(c.client);
      generation = c.session;
    }
    applyLook(c);
    // Browser tab and history show the name in the chosen language.
    document.title = text(c, "appName");
    if (!c.prefs.author) {
      if (!welcome || welcome.language !== c.prefs.language) {
        welcome = {
          node: welcomePage(c, () => {
            welcome = null;
            draw();
            handleHash();
          }),
          language: c.prefs.language,
        };
        root.replaceChildren(
          el("div", "welcome-shell", ...banners(), welcome.node),
        );
      }
      return;
    }
    welcome = null;
    const main = el("div", "app-main", ...banners());
    if (!c.prefs.activeCode)
      main.append(
        el(
          "main",
          "empty-start",
          el("h1", "", text(c, "welcome")),
          el("p", "muted", text(c, "noLists")),
          el(
            "div",
            "row wrap center",
            button(text(c, "newList"), () => createList(c), "button primary"),
            button(text(c, "join"), () => joinList(c), "button outline"),
          ),
        ),
      );
    else listPage(main);
    const source = el("a", "", text(c, "source"));
    source.href = "https://github.com/RetroPeter/GoodsList";
    main.append(el("footer", "app-footer", source));
    const shell = el(
      "div",
      "app-shell",
      menuBar(c, menuOpen, () => {
        menuOpen = !menuOpen;
        draw();
      }),
      sidebar(c, menuOpen, closeMenu),
      main,
    );
    if (c.message) {
      const toast = el(
        "div",
        "toast",
        el(
          "span",
          "",
          c.message === "transferred"
            ? text(c, "transferred").replace("{list}", c.messageTarget)
            : text(c, c.message as Key),
        ),
      );
      toast.setAttribute("role", "status");
      if (toastTimer === null)
        toastTimer = setTimeout(() => {
          toastTimer = null;
          c.message = "";
          c.undo = null;
          c.emit();
        }, TOAST_MS);
      if (c.undo)
        toast.append(
          button(text(c, "undo"), () => c.undo?.(), "button subtle"),
        );
      toast.append(
        iconButton("close", text(c, "close"), () => {
          c.message = "";
          c.undo = null;
          c.emit();
        }),
      );
      shell.append(toast);
    } else if (toastTimer !== null) {
      clearTimeout(toastTimer);
      toastTimer = null;
    }
    root.replaceChildren(shell);
    focused?.focus({ preventScroll: true });
    if (
      c.needsPrivacy &&
      !privacyShown &&
      !document.querySelector("dialog[open]")
    ) {
      privacyShown = true;
      privacy(c, true);
    }
  }
  const unsub = c.subscribe(draw);
  const scheme = matchMedia("(prefers-color-scheme: dark)");
  const schemeChanged = () => applyLook(c);
  scheme.addEventListener("change", schemeChanged);
  let handledHash = "";
  const initial = () => handleHash();
  function handleHash() {
    if (
      !c.prefs.author ||
      c.needsPrivacy ||
      document.querySelector("dialog[open]")
    )
      return;
    if (location.hash && location.hash !== handledHash) {
      handledHash = location.hash;
      joinList(c, location.href);
    }
    if (!location.hash) handledHash = "";
  }
  const afterClose = (event: Event) => {
    if ((event.target as HTMLElement).dataset.requiredPrivacy)
      privacyShown = false;
    queueMicrotask(() => {
      draw();
      handleHash();
    });
  };
  document.addEventListener("close", afterClose, true);
  const online = () => {
    draw();
    void c.retry();
  };
  const offline = () => draw();
  const hash = () => handleHash();
  const escape = (e: KeyboardEvent) => {
    if (
      e.key === "Escape" &&
      menuOpen &&
      !document.querySelector("dialog[open]")
    )
      closeMenu();
  };
  document.addEventListener("keydown", escape);
  window.addEventListener("online", online);
  window.addEventListener("offline", offline);
  window.addEventListener("hashchange", hash);
  let startY: number | null = null;
  root.addEventListener(
    "touchstart",
    (e) => {
      startY =
        window.scrollY === 0 && !document.querySelector("dialog[open]")
          ? (e.touches[0]?.clientY ?? null)
          : null;
    },
    { passive: true },
  );
  root.addEventListener(
    "touchend",
    (e) => {
      if (startY !== null && (e.changedTouches[0]?.clientY ?? 0) - startY > 100)
        void c.retry();
      startY = null;
    },
    { passive: true },
  );
  draw();
  void c.initialize().then(initial);
  return {
    setUpdate(fn: () => void) {
      update = fn;
      draw();
    },
    dispose() {
      unsub();
      document.removeEventListener("close", afterClose, true);
      images.dispose();
      window.removeEventListener("online", online);
      window.removeEventListener("offline", offline);
      window.removeEventListener("hashchange", hash);
      scheme.removeEventListener("change", schemeChanged);
      document.removeEventListener("keydown", escape);
    },
  };
}
