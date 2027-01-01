import { readFile } from 'node:fs/promises';
import { test, expect } from '@playwright/test';
import { shot } from '../../helpers/shots';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:activity Who did what', () => {
  test('an owner sees the login, a new env var and an invitation, and exports them', async ({ page }) => {
    const owner = seedWorkspace();
    await new LoginPage(page).loginWithPassword(owner.email, owner.password);
    await expect(page).toHaveURL(/\/projects\//);
    const project = new URL(page.url()).pathname.match(/\/orgs\/[^/]+\/projects\/[^/]+/)![0];
    const organization = project.replace(/\/projects.*/, '');

    await page.goto(`${project}/settings/env-vars`);
    await page.getByRole('button', { name: /(New|Add|Create)/ }).first().click();
    await page.getByLabel('Name').fill('SHOP_TOKEN');
    await page.getByLabel('Value').fill('a secret value');
    await page.getByRole('button', { name: /^(Create|Save|Add)/ }).last().click();
    await expect(page.getByText('SHOP_TOKEN').first()).toBeVisible();

    await page.goto(`${organization}/members`);
    await page.getByRole('button', { name: 'Invite member' }).click();
    await page.getByLabel('Email').fill('ana@example.com');
    await page.getByRole('button', { name: 'Create invitation' }).click();
    await page.getByRole('button', { name: 'Done' }).click();

    await page.getByRole('link', { name: 'Activity' }).click();
    const lines = page.locator('[data-role="activity-entry"]');
    await expect(lines.nth(0)).toContainText('invited');
    await expect(lines.nth(0)).toContainText('ana@example.com');
    await expect(lines.nth(1)).toContainText('created the env var');
    await expect(lines.nth(2)).toContainText('logged in');
    await expect(page.locator('[data-role="activity"]')).not.toContainText('a secret value');
    await shot(page, 'activity');

    await page.locator('[data-filter="secrets"]').click();
    await expect(lines).toHaveCount(1);
    const [download] = await Promise.all([
      page.waitForEvent('download'),
      page.getByRole('link', { name: 'Export CSV' }).click(),
    ]);
    const file = await readFile(await download.path(), 'utf8');
    expect(file).toContain('created the env var,SHOP_TOKEN');
    expect(file).not.toContain('ana@example.com');

    await page.getByLabel('Period').selectOption('1');
    await expect(page).toHaveURL(/kind=secrets&days=1/);
    await page.getByRole('link', { name: 'Change it' }).click();
    await shot(page, 'activity-settings');
  });
});
