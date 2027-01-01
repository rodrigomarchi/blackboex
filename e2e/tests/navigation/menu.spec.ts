import { test, expect } from '@playwright/test';
import { shot } from '../../helpers/shots';
import { startNew } from '../../helpers/start';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';
import { ProjectPage } from '../../pages/ProjectPage';

test.describe('@feature:navigation Menu', () => {
  test('goes through a project, to another one in the same area, and to the organization', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );
    const org = `/orgs/${workspace.org.slug}`;
    const base = `${org}/projects/${workspace.project.slug}`;
    const menu = page.locator('#app-sidebar-desktop');
    const open = menu.locator('[aria-current="page"][data-area]');

    await test.step('an empty project shows what can be made', async () => {
      await page.goto(base);
      await expect(page.locator('[data-role="empty-project"]')).toBeVisible();
      await expect(open).toHaveText('Overview');
      await shot(page, 'overview-empty');
    });

    await test.step('each area opens, and the menu says where it is', async () => {
      const areas = await menu.locator('[data-area]').allInnerTexts();
      expect(areas).toHaveLength(14);
      for (const area of areas) {
        await menu.getByRole('link', { name: area, exact: true }).click();
        await expect(open).toHaveText(area);
        await expect(page.locator('main header h1')).toBeVisible();
      }
    });

    await test.step('the settings are pages with an address', async () => {
      const tabs = page.locator('main nav').first();
      for (const [tab, path] of [
        ['Env Vars', 'env-vars'],
        ['LLM Integrations', 'integrations'],
        ['Members', 'members'],
      ]) {
        await tabs.getByRole('link', { name: tab }).click();
        await expect(page).toHaveURL(new RegExp(`${base}/settings/${path}$`));
        await expect(open).toHaveText('Settings');
      }
      await page.goBack();
      await expect(page).toHaveURL(/settings\/integrations$/);
    });

    await test.step('another project opens in the same area', async () => {
      await startNew(page, `${base}/pages`, 'meeting', 'Notes');
      await expect(page).toHaveURL(/\/edit$/);
      const sales = await new ProjectPage(page).createProject(
        workspace,
        'Sales',
      );
      await page.goto(`${org}/projects/${sales.slug}/tables`);

      await menu.getByTestId('project-switch').click();
      const search = menu.getByPlaceholder('Search projects');
      await expect(search).toBeFocused();
      await shot(page, 'project-switcher');
      await search.fill(workspace.project.name);
      await search.press('Enter');
      await expect(page).toHaveURL(new RegExp(`${base}/tables$`));
    });

    await test.step('the overview says what is inside', async () => {
      await menu.getByRole('link', { name: 'Overview' }).click();
      const pages = page.locator('[data-role="inside"][data-area="pages"]');
      await expect(pages).toContainText('1');
      await shot(page, 'overview');
    });

    await test.step('the organization has its own menu', async () => {
      await menu.getByTestId('project-switch').click();
      await menu.getByText('All projects').click();
      await expect(open).toHaveText('Projects');
      await expect(menu.locator('[data-area="flows"]')).toHaveCount(0);
      for (const area of ['Usage', 'Members', 'Activity', 'Settings']) {
        await menu.getByRole('link', { name: area, exact: true }).click();
        await expect(open).toHaveText(area);
      }
    });
  });

  test('works on a phone', async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );
    await page.goto(
      `/orgs/${workspace.org.slug}/projects/${workspace.project.slug}`,
    );
    const menu = page.locator('#app-sidebar-mobile');
    await expect(menu).toBeHidden();
    await page.getByRole('button', { name: 'Menu' }).click();
    await menu.getByRole('link', { name: 'Tables' }).click();
    await expect(page).toHaveURL(/\/tables$/);
    await expect(menu).toBeHidden();
  });
});
