import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:auth Slow connection', () => {
  test('keeps what a person typed before the page connected', async ({ page }) => {
    const workspace = seedWorkspace();
    const login = new LoginPage(page);
    let connect = () => {};
    const typed = new Promise<void>((resolve) => (connect = resolve));

    await page.route(/\/assets\/js\/app.*\.js/, async (route) => {
      await typed;
      await route.continue();
    });

    await page.goto('/users/log-in', { waitUntil: 'commit' });
    await login.passwordEmailInput.fill(workspace.email);
    await login.passwordInput.fill(workspace.password);
    connect();

    await expect(page.locator('.phx-connected').first()).toBeAttached();
    await expect(login.passwordEmailInput).toHaveValue(workspace.email);
    await expect(login.passwordInput).toHaveValue(workspace.password);
  });
});
