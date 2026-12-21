import type { Controller } from "../controller";
import { ApiError } from "../api";
import type { Key } from "../i18n";
import { button, text, materialIcon, type MaterialName } from "./dom";

type State = "done" | "running" | "offline" | "error";
const LOOK: Record<State, [MaterialName, Key]> = {
  done: ["done", "syncDone"],
  running: ["sync", "syncRunning"],
  offline: ["off", "syncOffline"],
  error: ["off", "syncError"],
};

function state(c: Controller): State {
  if (!navigator.onLine) return "offline";
  if (c.error) return c.error instanceof ApiError ? "error" : "offline";
  if (c.busy || !c.data) return "running";
  return "done";
}

/** Connection to the server, as in Codex Culinarium. A tap loads the list
 * again; when the server is unreachable it also says so. */
export function cloudButton(c: Controller, cls: string): HTMLButtonElement {
  const now = state(c);
  const [glyph, key] = LOOK[now];
  const label = text(c, key) + " · " + text(c, "refresh");
  const b = button(
    "",
    () => {
      // The web client keeps no offline queue, so it names the cause only.
      if (now === "offline")
        c.message = navigator.onLine ? "unreachable" : "offline";
      void c.retry();
    },
    "cloud " + cls,
  );
  b.dataset.state = now;
  b.append(materialIcon(glyph));
  b.setAttribute("aria-label", label);
  b.title = label;
  return b;
}
