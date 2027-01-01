import { test, expect, Page } from '@playwright/test';
import { connectAiServer, startAiServer } from '../../helpers/aiServer';
import { startOtherSite } from '../../helpers/otherSite';
import { shot } from '../../helpers/shots';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';

const ANSWER =
  'We repair **all kinds of bikes**, also the electric ones. Bring yours in the morning and most ' +
  'of them are ready on the same day. A repair costs from 30 dollars, and we call you before we ' +
  'change any part.';

// The code that the editor gives, for a site that can show it
async function publish(page: Page, site: string) {
  await page.getByLabel('Site 1', { exact: true }).fill(`${site}/any/page`);
  const preview = page.locator('[data-role="site-preview"]');
  await expect(preview).toContainText(site);
  await expect(preview).not.toContainText('/any');
  await page.getByTestId('interface-publish').click();
  await expect(page.locator('[data-role="share"]')).toBeVisible();
  return page.locator('[data-role="embed"] [data-role="code"]').innerText();
}

test.describe('@feature:other-sites Inside another site', () => {
  test.setTimeout(120_000);

  test('a chat and a form work in the sites that somebody chose, and only there', async ({
    page,
    browser,
  }) => {
    const ai = await startAiServer(() => ANSWER, undefined, { wordDelay: 90 });
    const site = await startOtherSite();
    const wrongSite = await startOtherSite();
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(workspace.email, workspace.password);
    const base = `/orgs/${workspace.org.slug}/projects/${workspace.project.slug}`;
    const { form, row } = await connectAiServer(page, workspace, ai.url);
    await form.locator('button[type="submit"]').click();
    await expect(row).toBeVisible();

    await page.goto(`${base}/chats`);
    await page.locator('[data-starter="support"]').click();
    await page.getByRole('button', { name: /^Create/ }).click();
    const chatCode = await publish(page, site.url);
    await page.locator('[data-role="embed"]').scrollIntoViewIfNeeded();
    await shot(page, 'embed-chat-settings');

    // The visitor has never seen this server
    const visitor = await (await browser.newContext()).newPage();
    const errors: string[] = [];
    visitor.on('pageerror', (error) => errors.push(error.message));
    site.show(chatCode);
    await visitor.goto(site.url);
    const button = visitor.locator('button[aria-expanded]');
    await expect(button).toBeVisible();
    await expect(visitor.locator('iframe')).toHaveCount(0);
    await shot(visitor, 'embed-chat-button');
    await button.click();

    const chat = visitor.frameLocator('iframe');
    await expect(chat.locator('.phx-connected').first()).toBeAttached();
    await shot(visitor, 'embed-chat-open');
    const field = chat.getByLabel('Message');
    await field.fill('Do you repair bikes?');
    await field.press('Enter');

    // It appears while the AI writes it
    const writing = chat.locator('[data-role="writing"]');
    await expect(writing).toContainText('all kinds of bikes');
    expect(await writing.innerText()).not.toContain('any part');
    await shot(visitor, 'embed-chat-writing');
    await expect(chat.getByText('change any part')).toBeVisible({ timeout: 30_000 });
    await expect(writing).toHaveCount(0);

    // Closed and open again, also after a new visit in the same tab
    await button.click();
    await expect(visitor.locator('iframe')).toBeHidden();
    await visitor.setViewportSize({ width: 390, height: 844 });
    await visitor.reload();
    await button.click();
    await expect(chat.getByText('change any part')).toBeVisible();
    await shot(visitor, 'embed-chat-phone');

    // The same code in a site that nobody chose, and the frame without the script
    wrongSite.show(chatCode);
    const stranger = await (await browser.newContext()).newPage();
    const asked = stranger.waitForEvent('requestfailed', (request) => request.url().includes('/embed/'));
    await stranger.goto(wrongSite.url);
    await asked;
    await expect(stranger.locator('button, iframe')).toHaveCount(0);
    const token = chatCode.match(/data-page="([^"]+)"/)![1];
    const server = new URL(page.url()).origin;
    wrongSite.show(`<iframe src="${server}/embed/c/${token}"></iframe>`);
    await stranger.goto(wrongSite.url);
    await expect(stranger.frameLocator('iframe').getByLabel('Message')).toHaveCount(0);

    // A form is in the place of the code, as tall as it needs
    await page.goto(`${base}/forms`);
    await page.locator('[data-starter="contact"]').click();
    await page.getByRole('button', { name: /^Create/ }).click();
    const formCode = await publish(page, site.url);
    await page.locator('[data-role="embed"]').scrollIntoViewIfNeeded();
    await shot(page, 'embed-form-settings');
    const [example] = await Promise.all([
      page.waitForEvent('popup'),
      page.getByRole('link', { name: 'Try it in a site' }).click(),
    ]);
    await expect(example.frameLocator('iframe').getByRole('button', { name: 'Send' })).toBeVisible();
    await shot(example, 'embed-example-site');

    site.show(formCode);
    await visitor.setViewportSize({ width: 1100, height: 1000 });
    await visitor.goto(site.url);
    const inside = visitor.frameLocator('iframe');
    await expect(inside.locator('.phx-connected').first()).toBeAttached();
    await expect
      .poll(() => inside.locator('html').evaluate((el) => el.scrollHeight - window.innerHeight))
      .toBe(0);
    await shot(visitor, 'embed-form');
    // The errors make it taller, and the frame too
    const height = () => visitor.locator('iframe').evaluate((el) => el.clientHeight);
    const before = await height();
    await inside.getByRole('button', { name: 'Send' }).click();
    await expect.poll(height).toBeGreaterThan(before);
    await inside.getByLabel('Name').fill('Ana');
    await inside.getByLabel('Email').fill('ana@example.com');
    await inside.getByLabel('Message').fill('Hello');
    await inside.getByRole('button', { name: 'Send' }).click();
    await expect(inside.getByText('Thank', { exact: false })).toBeVisible();
    await shot(visitor, 'embed-form-sent');

    // Closed, the site stays as it was
    await page.getByTestId('interface-unpublish').click();
    await expect(page.locator('[data-role="share"]')).toHaveCount(0);
    await visitor.goto(site.url);
    await visitor.waitForLoadState('networkidle');
    await expect(visitor.locator('iframe')).toHaveCount(0);
    await expect(visitor.getByText('See you soon')).toBeVisible();
    expect(errors).toEqual([]);

    [ai, site, wrongSite].forEach((server) => server.close());
  });
});
