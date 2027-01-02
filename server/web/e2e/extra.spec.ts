import { test, expect } from "@playwright/test";
test("privacy then shared-link confirmation does not silently save membership", async ({
  page,
  request,
}) => {
  const created = await request.post("http://127.0.0.1:8089/lists", {
    data: { name: "Einladung" },
  });
  const { code } = await created.json();
  await page.goto("http://127.0.0.1:8089/#" + code);
  await page.getByLabel("Dein Name").fill("Anna");
  await page.getByRole("button", { name: "Weiter", exact: true }).click();
  await page.getByRole("button", { name: "Verstanden", exact: true }).click();
  await expect(
    page.getByRole("dialog", { name: "Dieser Liste beitreten?" }),
  ).toBeVisible();
  await page.getByRole("button", { name: "Abbrechen", exact: true }).click();
  await expect(
    page
      .getByRole("button", { name: "Neue Einkaufsliste", exact: true })
      .first(),
  ).toBeVisible();
  expect(
    await page.evaluate(
      () =>
        JSON.parse(
          localStorage.getItem(
            Object.keys(localStorage).find((k) =>
              k.endsWith(":http://127.0.0.1:8089/"),
            )!,
          )!,
        ).memberships,
    ),
  ).toEqual([]);
});
test("reorders using only the drag handle", async ({ page, request }) => {
  const created = await request.post("/lists", {
    data: { name: "Reihenfolge" },
  });
  const { code } = await created.json();
  const headers = { "X-GoodsList-List": code };
  await request.post("/items", {
    headers,
    data: { text: "Brot, Milch, Käse", author: "Anna" },
  });
  await page.goto("/#" + code);
  await page.getByLabel("Dein Name").fill("Anna");
  await page.getByRole("button", { name: "Weiter", exact: true }).click();
  await page.getByRole("button", { name: "Weiter", exact: true }).click();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  const rows = page.locator(".list-content > .items > .item");
  await expect(rows).toHaveCount(3);
  await expect(rows.locator(".move-actions")).toHaveCount(0);
  const handle = rows.last().locator(".drag-handle");
  await expect(handle).toBeVisible();
  await expect(handle).toBeEnabled();
  // Locator actions retry if onboarding redraws the list before pointerdown.
  await handle.dragTo(rows.first(), { targetPosition: { x: 10, y: 3 } });
  await expect(rows.first().locator(".item-text")).toHaveText("Käse");
});

test("an invitation offers the open-in-app action before entering a browser name", async ({
  page,
  request,
}) => {
  const response = await request.post("/lists", { data: { name: "Android" } });
  const { code } = await response.json();
  await page.goto("/#" + code);
  await expect(
    page.getByRole("link", { name: "In App öffnen" }),
  ).toHaveAttribute("href", /^goodslist:\/\/join\?api=/);
  expect(
    await page.evaluate(() =>
      Object.values(localStorage).some((v) => v.includes("Android")),
    ),
  ).toBe(false);
});
test("a newer photo selection wins even when the older decode finishes later", async ({
  page,
  request,
}) => {
  const response = await request.post("/lists", {
    data: { name: "Fotoauswahl" },
  });
  const { code } = await response.json();
  await page.goto("/#" + code);
  await page.getByLabel("Dein Name").fill("Anna");
  await page.getByRole("button", { name: "Weiter", exact: true }).click();
  await page.getByRole("button", { name: "Weiter", exact: true }).click();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await page
    .getByRole("button", { name: "Foto hinzufügen", exact: true })
    .click();
  const make = async (color: string) =>
    Buffer.from(
      await page.evaluate((color) => {
        const canvas = document.createElement("canvas");
        canvas.width = 32;
        canvas.height = 32;
        const ctx = canvas.getContext("2d")!;
        ctx.fillStyle = color;
        ctx.fillRect(0, 0, 32, 32);
        return canvas.toDataURL().split(",")[1];
      }, color),
      "base64",
    );
  const red = await make("red"),
    blue = await make("blue");
  await page.evaluate(() => {
    const decode = HTMLImageElement.prototype.decode;
    let count = 0;
    (window as any).releasePhoto = null;
    HTMLImageElement.prototype.decode = async function () {
      await decode.call(this);
      if (count++ === 0)
        await new Promise<void>(
          (resolve) => ((window as any).releasePhoto = resolve),
        );
    };
  });
  const file = page.locator("input[type=file]").first();
  await file.setInputFiles({
    name: "red.png",
    mimeType: "image/png",
    buffer: red,
  });
  await expect
    .poll(() => page.evaluate(() => typeof (window as any).releasePhoto))
    .toBe("function");
  await file.setInputFiles({
    name: "blue.png",
    mimeType: "image/png",
    buffer: blue,
  });
  await expect(page.locator(".upload-preview")).toBeVisible();
  const latest = await page.locator(".upload-preview").getAttribute("src");
  await page.evaluate(() => (window as any).releasePhoto());
  await page.waitForTimeout(150);
  await expect(page.locator(".upload-preview")).toHaveAttribute("src", latest!);
});
test("an item draft survives disconnecting and reconnecting", async ({
  page,
  request,
  context,
}) => {
  const response = await request.post("/lists", {
    data: { name: "Reconnect" },
  });
  const { code } = await response.json();
  await page.goto("/#" + code);
  await page.getByLabel("Dein Name").fill("Anna");
  await page.getByRole("button", { name: "Weiter", exact: true }).click();
  await page.getByRole("button", { name: "Weiter", exact: true }).click();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await expect(
    page.getByRole("button", { name: "Hinzufügen", exact: true }),
  ).toBeEnabled();
  await page.getByLabel("Was fehlt?").fill("Ungespeicherter Entwurf");
  await context.setOffline(true);
  await context.setOffline(false);
  await expect(page.getByLabel("Was fehlt?")).toHaveValue(
    "Ungespeicherter Entwurf",
  );
});

test("info dialog names the version and links the source", async ({ page }) => {
  await page.goto("/");
  await page.getByLabel("Dein Name").fill("Anna");
  await page.getByRole("button", { name: "Weiter", exact: true }).click();
  await page.getByRole("button", { name: "Info", exact: true }).click();
  const dlg = page.getByRole("dialog", { name: "Über GoodsList" });
  await expect(dlg.getByText(/^Version \d+\.\d+\.\d+/)).toBeVisible();
  await expect(dlg.getByRole("link", { name: "Quellcode" })).toHaveAttribute(
    "href",
    "https://github.com/RetroPeter/GoodsList",
  );
});
test("large text enlarges rows, add bar and item dialog and survives a reload", async ({
  page,
  request,
}) => {
  const created = await request.post("/lists", { data: { name: "Groß" } });
  const { code } = await created.json();
  await request.post("/items", {
    headers: { "X-GoodsList-List": code },
    data: { text: "Tomaten", amount: "500 g", author: "Anna" },
  });
  await page.goto("/#" + code);
  await page.getByLabel("Dein Name").fill("Anna");
  await page.getByRole("button", { name: "Weiter", exact: true }).click();
  await page.getByRole("button", { name: "Weiter", exact: true }).click();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  const row = page.locator(".list-content > .items > .item");
  await expect(row).toHaveCount(1);
  // The list is redrawn on every change: measure again if the node was
  // replaced in between.
  const box = async (selector: string) => {
    let value = { x: 0, y: 0, width: 0, height: 0 };
    await expect(async () => {
      const found = await page.locator(selector).first().boundingBox();
      expect(found).not.toBeNull();
      value = found!;
    }).toPass();
    return value;
  };
  const height = async (selector: string) => (await box(selector)).height;
  const before = {
    text: await height(".item-text"),
    add: await height(".add-area input"),
  };

  await page.getByRole("button", { name: "Einstellungen" }).first().click();
  const settings = page.getByRole("dialog", { name: "Einstellungen" });
  // Switched off, there is nothing to choose from.
  await expect(settings.getByRole("button", { name: "Riesig" })).toHaveCount(0);
  await settings.getByRole("switch", { name: /Große Schrift/ }).check();
  await expect(page.locator("html")).toHaveAttribute("data-text", "large");
  await settings.getByRole("button", { name: "Riesig", exact: true }).click();
  await expect(page.locator("html")).toHaveAttribute("data-text", "huge");
  await settings.getByRole("button", { name: "Speichern", exact: true }).click();
  await expect(page.getByRole("dialog")).toHaveCount(0);

  // Whole pixels: the browser rounds the enlarged line to the pixel grid.
  for (const [selector, was] of [
    [".item-text", before.text],
    [".add-area input", before.add],
  ] as const) {
    const grown = (await height(selector)) / was;
    expect(grown).toBeGreaterThan(1.65);
    expect(grown).toBeLessThan(1.85);
  }
  // The amount sits below the name instead of beside it.
  const name = await box(".item-text");
  const amount = await box(".item-amount");
  expect(amount.y).toBeGreaterThanOrEqual(name.y + name.height);
  await row.getByRole("button", { name: /bearbeiten/i }).click();
  const zoom = await page
    .locator(".item-dialog .dialog-body")
    .evaluate((node) => getComputedStyle(node).zoom);
  expect(Number(zoom)).toBe(1.75);
  await page.keyboard.press("Escape");

  await page.reload();
  await expect(page.locator("html")).toHaveAttribute("data-text", "huge");
  await page.getByRole("button", { name: "Einstellungen" }).first().click();
  await settings.getByRole("switch", { name: /Große Schrift/ }).uncheck();
  await expect(page.locator("html")).not.toHaveAttribute("data-text");
});
