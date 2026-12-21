import { test, expect } from "@playwright/test";

async function lists(page: any) {
  await page.goto("/");
  await page.getByLabel("Dein Name").fill("Alex");
  await page.getByRole("button", { name: "Weiter", exact: true }).click();
  await page
    .getByRole("button", { name: "Neue Einkaufsliste", exact: true })
    .first()
    .click();
  await page.getByLabel("Name der Liste").fill("Food");
  await page
    .getByRole("dialog")
    .getByRole("button", { name: "Speichern", exact: true })
    .click();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  const current = () =>
    page.locator(".side-list[aria-current=true]").getAttribute("data-code");
  const source = await current();
  await page
    .getByRole("button", { name: "Neue Einkaufsliste", exact: true })
    .first()
    .click();
  await page.getByLabel("Name der Liste").fill("Clothes");
  await page
    .getByRole("dialog")
    .getByRole("button", { name: "Speichern", exact: true })
    .click();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  const target = await current();
  await page.locator(`.side-list[data-code="${source}"]`).click();
  await expect(page.getByRole("heading", { name: "Food" })).toBeVisible();
  await page.getByLabel("Was fehlt?").fill("Milk");
  await page.getByRole("button", { name: "Hinzufügen", exact: true }).click();
  await expect(
    page.getByRole("button", { name: "Bearbeiten Milk" }),
  ).toBeVisible();
  return { source: source!, target: target! };
}

test("edit dropdown moves with text changes and undo restores the original item", async ({
  page,
  request,
}) => {
  const { source, target } = await lists(page);
  await page.getByRole("button", { name: "Bearbeiten Milk" }).click();
  await page
    .getByRole("dialog")
    .getByLabel("Liste", { exact: true })
    .selectOption(target);
  await page.getByRole("dialog").getByLabel("Was fehlt?").fill("Shirt");
  await page
    .getByRole("dialog")
    .getByRole("button", { name: "Verschieben", exact: true })
    .click();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await expect(page.getByRole("status")).toContainText("Clothes");
  expect(
    await page
      .locator(".side-list[aria-current=true]")
      .getAttribute("data-code"),
  ).toBe(source);
  const targetData = await (
    await request.get("/list", { headers: { "X-GoodsList-List": target } })
  ).json();
  expect(targetData.items).toHaveLength(1);
  expect(targetData.items[0].text).toBe("Shirt");
  await page.getByRole("button", { name: "Rückgängig", exact: true }).click();
  await expect(
    page.getByRole("button", { name: "Bearbeiten Milk" }),
  ).toBeVisible();
  const after = await (
    await request.get("/list", { headers: { "X-GoodsList-List": target } })
  ).json();
  expect(after.items).toEqual([]);
});

test("a destination duplicate keeps the editor and source item", async ({
  page,
  request,
}) => {
  const { source, target } = await lists(page);
  await request.post("/items", {
    headers: { "X-GoodsList-List": target },
    data: { text: "Shirt" },
  });
  await page.getByRole("button", { name: "Bearbeiten Milk" }).click();
  await page
    .getByRole("dialog")
    .getByLabel("Liste", { exact: true })
    .selectOption(target);
  await page.getByRole("dialog").getByLabel("Was fehlt?").fill("Shirt");
  await page
    .getByRole("dialog")
    .getByRole("button", { name: "Verschieben", exact: true })
    .click();
  await expect(page.getByRole("dialog").getByRole("alert")).toContainText(
    "bereits",
  );
  await expect(page.getByRole("dialog").getByLabel("Was fehlt?")).toHaveValue(
    "Shirt",
  );
  const original = await (
    await request.get("/list", { headers: { "X-GoodsList-List": source } })
  ).json();
  expect(original.items[0].text).toBe("Milk");
});
