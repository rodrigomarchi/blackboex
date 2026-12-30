import { Page } from '@playwright/test';

/** Saves a picture of the page when `SHOTS` is a directory, to look at the design. */
export async function shot(page: Page, name: string) {
  if (!process.env.SHOTS) return;
  await page.waitForTimeout(400);
  await page.screenshot({ path: `${process.env.SHOTS}/${name}.png` });
}
