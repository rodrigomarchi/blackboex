import { readFile } from 'node:fs/promises';
import { test, expect, Page } from '@playwright/test';
import { appCode } from '../../helpers/appCode';
import { shot } from '../../helpers/shots';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';

const INSIDE = /\/orgs\/[^/]+\/projects\/[^/]+/;

async function firstStep(page: Page, email: string, password: string) {
  const login = new LoginPage(page);
  await login.open();
  await login.passwordEmailInput.fill(email);
  await login.passwordInput.fill(password);
  await login.passwordForm.getByRole('button', { name: /Log in/ }).click();
  await expect(page).toHaveURL(/log-in\/code/);
}

async function secondStep(page: Page, code: string) {
  await page.getByLabel('Code of your app').fill(code);
  await page.getByRole('button', { name: 'Continue' }).click();
}

test.describe('@feature:auth Login in two steps', () => {
  test.setTimeout(120_000);

  test('a person turns it on, logs in with a code, and an owner helps who lost the phone', async ({
    page,
    browser,
  }) => {
    const owner = seedWorkspace();
    await new LoginPage(page).loginWithPassword(owner.email, owner.password);
    await page.goto('/users/settings');
    await shot(page, 'two-steps-settings');
    await page.getByRole('link', { name: /Login in two steps/ }).click();
    await expect(page.getByRole('img', { name: /Picture for your app/ })).toBeVisible();
    await shot(page, 'two-steps-setup');

    const key = await page.locator('[data-role="key"]').innerText();
    await page.getByLabel('6 numbers of the app').fill('000000');
    await page.getByRole('button', { name: 'Turn on' }).click();
    await expect(page.getByText('This code is not right')).toBeVisible();
    await page.getByLabel('6 numbers of the app').fill(appCode(key));
    await page.getByRole('button', { name: 'Turn on' }).click();
    const kept = page.locator('[data-role="recovery-codes"] li');
    await expect(kept).toHaveCount(10);
    const codes = await kept.allInnerTexts();
    await shot(page, 'two-steps-recovery-codes');

    const [download] = await Promise.all([
      page.waitForEvent('download'),
      page.getByRole('link', { name: 'Download' }).click(),
    ]);
    expect(await readFile(await download.path(), 'utf8')).toContain(codes.join('\n'));
    await page.getByRole('button', { name: 'I kept them' }).click();
    await expect(page.locator('[data-role="codes-left"]')).toContainText('10 of 10');
    await shot(page, 'two-steps-on');

    // The next login asks for a code
    await page.getByRole('link', { name: 'Log out' }).click();
    await firstStep(page, owner.email, owner.password);
    await shot(page, 'two-steps-login');
    await secondStep(page, '000000');
    await expect(page.getByText('This code is not right')).toBeVisible();
    await secondStep(page, appCode(key, 1));
    await expect(page).toHaveURL(INSIDE);

    // A new person of the organization
    const email = `phone-${Date.now()}@example.com`;
    const password = 'their-password-123';
    await page.goto(`/orgs/${owner.org.slug}/members`);
    await page.getByRole('button', { name: 'Invite member' }).click();
    await page.locator('#invite-form').getByLabel('Email').fill(email);
    await page.getByRole('button', { name: 'Create invitation' }).click();
    const invitation = await page.getByLabel('Invitation link').inputValue();
    await page.getByRole('button', { name: 'Done' }).click();

    const member = await (await browser.newContext()).newPage();
    await member.goto(new URL(invitation).pathname);
    await member.getByLabel('Password (min 12 chars)').fill(password);
    await member.getByLabel('Confirm password').fill(password);
    await member.getByRole('button', { name: 'Accept invitation' }).click();
    await expect(member).toHaveURL(/\/orgs\//);

    // The owner requires it, and the person has to turn it on
    await page.reload();
    await page.getByRole('switch', { name: /Everyone needs/ }).click();
    await expect(page.getByRole('switch', { name: /Everyone needs/ })).toBeChecked();
    await member.goto(`/orgs/${owner.org.slug}/projects`);
    await expect(member.locator('[data-role="required"]')).toContainText('needs it');
    await shot(member, 'two-steps-required');
    const theirKey = await member.locator('[data-role="key"]').innerText();
    await member.getByLabel('6 numbers of the app').fill(appCode(theirKey));
    await member.getByRole('button', { name: 'Turn on' }).click();
    const recovery = await member.locator('[data-role="recovery-codes"] li').first().innerText();
    await member.goto(`/orgs/${owner.org.slug}/projects`);
    await expect(member).toHaveURL(/\/projects$/);

    // Without the phone: a recovery code, or the owner
    await member.getByRole('link', { name: 'Log out' }).click();
    await firstStep(member, email, password);
    await secondStep(member, recovery);
    await expect(member.getByText('9 are left')).toBeVisible();
    await member.getByRole('link', { name: 'Log out' }).click();

    await page.reload();
    await shot(page, 'two-steps-members');
    const row = page.getByRole('row').filter({ hasText: email });
    await row.getByRole('button', { name: 'Lost the phone' }).click();
    await shot(page, 'two-steps-lost-phone');
    await page.getByRole('button', { name: 'Turn off', exact: true }).click();
    await expect(row).toContainText('Off');
    await new LoginPage(member).open();
    await member.locator('#login_form_password input[name="user[email]"]').fill(email);
    await member.locator('#login_form_password input[type="password"]').fill(password);
    await member.locator('#login_form_password').getByRole('button', { name: /Log in/ }).click();
    await expect(member).not.toHaveURL(/log-in/);
  });
});
