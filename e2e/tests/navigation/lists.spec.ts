import { test, expect, Locator, Page } from '@playwright/test';
import { shot } from '../../helpers/shots';
import { startNew } from '../../helpers/start';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';

/** Sortable needs the mouse to move in small steps. */
async function drag(page: Page, from: Locator, to: Locator, below: number) {
  const start = (await from.boundingBox())!;
  const end = (await to.boundingBox())!;
  await page.mouse.move(start.x + start.width / 2, start.y + start.height / 2);
  await page.mouse.down();
  await page.mouse.move(start.x + 10, start.y - 10, { steps: 5 });
  await page.mouse.move(end.x + 20, end.y + end.height * below, { steps: 15 });
  await page.waitForTimeout(200);
  await page.mouse.move(end.x + 24, end.y + end.height * below - 4, { steps: 5 });
  await page.waitForTimeout(200);
  await page.mouse.up();
}

test.describe('@feature:navigation Lists', () => {
  test('pages move by dragging, and a flow goes to another project', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );
    const org = `/orgs/${workspace.org.slug}`;
    const base = `${org}/projects/${workspace.project.slug}`;

    await test.step('a list with nothing shows how to start', async () => {
      await page.goto(`${base}/pages`);
      await expect(page).toHaveURL(new RegExp(`${base}/pages$`));
      await expect(page.locator('[data-role="start-points"]')).toBeVisible();
    });

    await test.step('the order of the pages changes, and stays', async () => {
      for (const title of ['First', 'Second', 'Third']) {
        await startNew(page, `${base}/pages`, 'meeting', title);
        await expect(page).toHaveURL(/\/edit$/);
      }
      await page.goto(`${base}/pages`);
      const rows = page.locator('[data-role="page-row"]');
      const titles = page.locator('[data-role="page-row"] a.block');
      await expect(titles).toHaveText(['First', 'Second', 'Third']);
      await page.waitForSelector('.phx-connected');

      await drag(
        page,
        rows.nth(2).locator('[data-tree-grip]'),
        rows.nth(0),
        0.1,
      );
      await expect(titles).toHaveText(['Third', 'First', 'Second']);
      await page.reload();
      await expect(titles).toHaveText(['Third', 'First', 'Second']);
      await shot(page, 'list-pages');
    });

    await test.step('a flow goes to another project', async () => {
      await startNew(page, `${base}/flows`, 'hello_world', 'Traveler');
      await expect(page).toHaveURL(/\/edit$/);
      await page.goto(`${org}/projects/new`);
      await page.getByLabel('Name').fill('Sales');
      await page.keyboard.press('Enter');
      await page.waitForURL(/projects\/sales/);
      const sales = new URL(page.url()).pathname;

      await page.goto(`${base}/flows`);
      await shot(page, 'list-flows');
      const card = page
        .locator('[data-role="thing-card"]')
        .filter({ hasText: 'Traveler' });
      await card.getByRole('button', { name: /^What to do/ }).click();
      await card.getByText('Move to a project').click();
      await shot(page, 'list-move');
      await page
        .locator('#list-move')
        .getByRole('button', { name: 'Sales' })
        .click();
      await expect(page.getByText('Traveler is now in Sales.')).toBeVisible();
      await expect(card).toHaveCount(0);

      await page.goto(`${sales}/flows`);
      await expect(card).toHaveCount(1);
    });

    await test.step('the projects say what they have', async () => {
      await page.goto(`${org}/projects`);
      const sales = page
        .locator('[data-role="thing-card"]')
        .filter({ hasText: 'Sales' });
      await expect(sales.locator('[title="1 flow"]')).toHaveCount(1);
      await shot(page, 'list-projects');
    });
  });
});

test('the name in a header goes to another thing of the same kind', async ({
  page,
}) => {
  const workspace = seedWorkspace();
  await new LoginPage(page).loginWithPassword(
    workspace.email,
    workspace.password,
  );
  const base = `/orgs/${workspace.org.slug}/projects/${workspace.project.slug}`;
  for (const title of ['Alpha notes', 'Beta notes']) {
    await startNew(page, `${base}/pages`, 'meeting', title);
    await expect(page).toHaveURL(/\/edit$/);
  }

  const name = page.getByTestId('thing-switch');
  const search = page.getByPlaceholder('Search pages');
  await expect(name).toHaveText('Beta notes');
  await name.click();
  await expect(search).toBeFocused();
  await shot(page, 'thing-switcher');
  await page.keyboard.press('Escape');
  await expect(search).toHaveCount(0);

  await name.click();
  await search.fill('alpha');
  await search.press('Enter');
  await expect(name).toHaveText('Alpha notes');
});
