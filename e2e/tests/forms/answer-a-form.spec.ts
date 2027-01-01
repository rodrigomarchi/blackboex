import { test, expect } from '@playwright/test';
import { shot } from '../../helpers/shots';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:forms Forms', () => {
  test.setTimeout(90_000);

  test('a person publishes a form, and others answer it without an account', async ({
    page,
    browser,
  }) => {
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(workspace.email, workspace.password);
    const base = `/orgs/${workspace.org.slug}/projects/${workspace.project.slug}`;

    await page.goto(`${base}/forms`);
    await expect(page.getByText('a flow does the rest')).toBeVisible();
    await shot(page, 'forms-empty');

    // From a starting point: a table, a flow and the form
    await page.locator('[data-starter="event"]').click();
    await page.getByRole('button', { name: /^Create/ }).click();
    const preview = page.locator('[data-role="interface-preview"]');
    await expect(preview).toContainText('Event sign-up');
    await page.getByLabel('Title').fill('Elixir meetup');
    await expect(preview).toContainText('Elixir meetup');
    await page.getByRole('radio', { name: 'Teal' }).click();
    await page.getByLabel('Label of people').fill('How many are you?');
    await expect(preview).toContainText('How many are you?');
    await shot(page, 'forms-design');

    await page.getByTestId('interface-publish').click();
    const share = page.locator('[data-role="share"]');
    await expect(share).toBeVisible();
    await shot(page, 'forms-published');
    const url = await share.locator('[data-role="url"]').innerText();

    // Somebody without an account
    const visitor = await (await browser.newContext()).newPage();
    await visitor.goto(url);
    await expect(visitor.locator('.phx-connected').first()).toBeAttached();
    await shot(visitor, 'public-form');
    await visitor.getByTestId('form-send').click();
    await expect(visitor.getByText('Is required').first()).toBeVisible();
    await shot(visitor, 'public-form-errors');
    await visitor.getByLabel('Name').fill('Ana Lima');
    await visitor.getByLabel('Email').fill('ana@example.com');
    await visitor.getByLabel('How many are you?').fill('2');
    await visitor.getByText('VIP').click();
    await visitor.getByTestId('form-send').click();
    await expect(visitor.getByText('Your place is saved')).toBeVisible();
    await shot(visitor, 'public-form-sent');
    await visitor.setViewportSize({ width: 390, height: 844 });
    await visitor.getByRole('button', { name: 'Send another' }).click();
    await expect(visitor.getByLabel('Name')).toHaveValue('');
    await shot(visitor, 'public-form-phone');

    // The answer, and the row that the flow wrote
    await page.getByRole('link', { name: /^Answers/ }).click();
    const row = page.locator('[data-role="table-row"]');
    await expect(row).toContainText('Ana Lima');
    await row.locator('a').first().click();
    const drawer = page.locator('[data-role="answer-drawer"]');
    await expect(drawer).toContainText('ana@example.com');
    await expect(drawer.locator('[data-role="answer-status"]')).toContainText('ended well', {
      timeout: 30_000,
    });
    await shot(page, 'forms-answers');

    await page.goto(`${base}/forms`);
    await expect(page.locator('[data-role="thing-card"]')).toContainText('Elixir meetup');
    await shot(page, 'forms-list');
    await page.goto(`${base}/tables`);
    await page.getByRole('link', { name: 'Guests', exact: true }).click();
    await expect(page.locator('[data-role="table-row"]')).toContainText('Ana Lima');

    // It stops
    await page.goto(`${base}/forms`);
    await page.getByRole('link', { name: 'Elixir meetup' }).click();
    await page.getByTestId('interface-unpublish').click();
    await expect(share).toHaveCount(0);
    await visitor.reload();
    await expect(visitor.getByText('This form is closed')).toBeVisible();
    await shot(visitor, 'public-form-closed');
  });
});
