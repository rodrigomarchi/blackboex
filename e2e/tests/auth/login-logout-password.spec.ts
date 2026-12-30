import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:auth Authentication and account', () => {
  test('rejects invalid login, removes route access on logout, and applies password changes', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    const login = new LoginPage(page);

    await login.open();
    await page
      .locator('#login_form_password input[name="user[email]"]')
      .fill(workspace.email);
    await page
      .locator('#login_form_password input[type="password"]')
      .fill('wrong-password-123');
    await page
      .locator('#login_form_password')
      .getByRole('button', { name: /Log in/ })
      .click();
    await expect(page).toHaveURL(/\/users\/log-in/);
    await expect(page.getByText('Invalid email or password')).toBeVisible();

    await login.loginWithPassword(workspace.email, workspace.password);
    await page.getByRole('link', { name: 'Log out' }).click();
    await expect(page).toHaveURL(/\/users\/log-in/);

    await page.goto(
      `/orgs/${workspace.org.slug}/projects/${workspace.project.slug}`,
    );
    await expect(page).toHaveURL(/\/users\/log-in/);

    await login.loginWithPassword(workspace.email, workspace.password);
    await page.goto('/users/settings');
    await expect(
      page.getByRole('heading', { name: 'Account Settings' }),
    ).toBeVisible();

    const nextPassword = 'new-password-12345';
    await page.getByLabel('New password', { exact: true }).fill(nextPassword);
    await page
      .getByLabel('Confirm new password', { exact: true })
      .fill(nextPassword);
    await page.getByRole('button', { name: 'Save Password' }).click();
    await expect(
      page.getByText('Password updated successfully!'),
    ).toBeVisible();

    await page.getByRole('link', { name: 'Log out' }).click();

    await login.open();
    await page
      .locator('#login_form_password input[name="user[email]"]')
      .fill(workspace.email);
    await page
      .locator('#login_form_password input[type="password"]')
      .fill(workspace.password);
    await page
      .locator('#login_form_password')
      .getByRole('button', { name: /Log in/ })
      .click();
    await expect(page).toHaveURL(/\/users\/log-in/);
    await expect(page.getByText('Invalid email or password')).toBeVisible();

    await login.loginWithPassword(workspace.email, nextPassword);
  });
});
