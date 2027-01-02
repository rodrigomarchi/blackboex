import { test, expect } from '@playwright/test';
import { AiRequest, connectAiServer, startAiServer } from '../../helpers/aiServer';
import { shot } from '../../helpers/shots';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';

// Only the replies matter here: the prompt has what the person wrote
const reply = ({ body }: AiRequest) => {
  const prompt = JSON.stringify(body.messages);
  if (prompt.includes('And on Saturday?'))
    return 'We are **closed** on weekends. You can write to us at any time, and we answer on Monday.';
  return 'We are open:\n\n- Monday to Friday, from 9:00 to 18:00\n- Closed on holidays\n\nCan I help with anything else?';
};

test.describe('@feature:chats Chats', () => {
  test.setTimeout(120_000);

  test('a person publishes a chat, and others talk with it without an account', async ({
    page,
    browser,
  }) => {
    const server = await startAiServer(reply);
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(workspace.email, workspace.password);
    const base = `/orgs/${workspace.org.slug}/projects/${workspace.project.slug}`;

    await page.goto(`${base}/chats`);
    await expect(page.getByText('Talk with people')).toBeVisible();
    await shot(page, 'chats-empty');

    // Without a provider, it says what is missing
    await page.locator('[data-starter="support"]').click();
    await page.getByRole('button', { name: /^Create/ }).click();
    await expect(page.locator('[data-role="missing-ai"]')).toBeVisible();
    await shot(page, 'chats-without-ai');
    const editor = page.url();
    const { form, row } = await connectAiServer(page, workspace, server.url);
    await form.locator('button[type="submit"]').click();
    await expect(row).toBeVisible();

    await page.goto(editor);
    await expect(page.locator('[data-role="missing-ai"]')).toHaveCount(0);
    const preview = page.locator('[data-role="interface-preview"]');
    await page.getByLabel('Title').fill('Help of the bike shop');
    await page.getByLabel('Suggestion 4').fill('Do you repair bikes?');
    await expect(preview).toContainText('Do you repair bikes?');
    await page.getByRole('radio', { name: 'Violet' }).click();
    await page.getByTestId('interface-publish').click();
    const share = page.locator('[data-role="share"]');
    await expect(share).toBeVisible();
    await shot(page, 'chats-design');
    const url = await share.locator('[data-role="url"]').innerText();

    // Somebody without an account
    const visitor = await (await browser.newContext()).newPage();
    await visitor.goto(url);
    await expect(visitor.locator('.phx-connected').first()).toBeAttached();
    await shot(visitor, 'public-chat');
    await visitor.getByRole('button', { name: 'What are your opening hours?' }).click();
    await expect(visitor.locator('[data-role="turn"]')).toHaveCount(1);
    await shot(visitor, 'public-chat-writing');
    await expect(visitor.getByText('Monday to Friday')).toBeVisible({ timeout: 30_000 });

    // The next message waits for the end of the answer
    await expect(visitor.locator('[data-role="writing"]')).toHaveCount(0);
    const field = visitor.getByLabel('Message');
    await field.fill('Thank you.');
    await field.press('Shift+Enter');
    await field.pressSequentially('And on Saturday?');
    await field.press('Enter');
    await expect(field).toHaveValue('');
    await expect(visitor.getByText('closed on weekends')).toBeVisible({ timeout: 30_000 });
    await shot(visitor, 'public-chat-talking');

    // The history goes to the model
    expect(JSON.stringify(server.requests.at(-1)?.body.messages)).toContain('Closed on holidays');

    // A reload goes on with the same conversation, also in a small screen
    await visitor.setViewportSize({ width: 390, height: 844 });
    await visitor.reload();
    await expect(visitor.locator('[data-role="turn"]')).toHaveCount(2);
    await shot(visitor, 'public-chat-phone');
    await visitor.getByTestId('chat-new').click();
    await expect(visitor.locator('[data-role="turn"]')).toHaveCount(0);
    await visitor.reload();
    await expect(visitor.locator('.phx-connected').first()).toBeAttached();
    await expect(visitor.locator('[data-role="turn"]')).toHaveCount(0);

    // What the project sees
    await page.getByRole('link', { name: /^Conversations/ }).click();
    const conversation = page.locator('[data-role="open-conversation"]');
    await expect(conversation).toContainText('closed on weekends');
    await shot(page, 'chats-conversations');
    await conversation.getByRole('link', { name: /See each step/ }).first().click();
    await expect(page).toHaveURL(/flows\/.*execution=/);
    await shot(page, 'chats-step');

    // The AI can only read the table, until somebody allows more
    await page.locator('aside').getByTitle('Close').click();
    await page.locator('.drawflow-node').filter({ hasText: 'Answer' }).click();
    await page.getByRole('button', { name: /^Tools/ }).click();
    const table = page.locator('[data-role="permission"]').filter({ hasText: 'Questions and answers' });
    await expect(table.getByRole('checkbox', { name: 'Read:' })).toBeChecked();
    await expect(table.getByRole('checkbox', { name: 'Delete:' })).not.toBeChecked();
    await expect(table.getByRole('switch')).toHaveCount(0);
    await table.getByRole('checkbox', { name: 'Add:' }).click();
    await expect(table.getByRole('switch')).toBeVisible();
    await shot(page, 'chats-permissions');

    await page.goto(`${base}/chats`);
    await expect(page.locator('[data-role="thing-card"]')).toContainText('Help of the bike shop');
    await shot(page, 'chats-list');

    await page.goto(editor);
    await page.getByTestId('interface-unpublish').click();
    await expect(share).toHaveCount(0);
    await visitor.reload();
    await expect(visitor.getByText('This chat is closed')).toBeVisible();
    server.close();
  });
});
