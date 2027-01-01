import { expect, Page } from '@playwright/test';

/** Makes a new thing in `/new`, as a person does: chooses how to start, and gives it a name. */
export async function startNew(
  page: Page,
  area: string,
  starter: string,
  name: string,
) {
  await page.goto(`${area}/new`);
  await page.locator(`[data-starter="${starter}"]`).click();
  await expect(page).toHaveURL(new RegExp(`/new/${starter}`));
  await page.locator('#start-form input[name="name"]').fill(name);
  await page.locator('#start-form button[type="submit"]').click();
}
