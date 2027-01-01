import { test, expect } from '@playwright/test';
import {
  AiRequest,
  connectAiServer,
  startAiServer,
} from '../../helpers/aiServer';
import { shot } from '../../helpers/shots';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

type Message = { role: string; content: unknown };

// The model searches first, and then writes the source of the first piece that it receives
const reply = ({ body }: AiRequest) => {
  const last = (body.messages as Message[]).at(-1)!;
  if (last.role !== 'tool') return { query: 'warranty cover' };
  const [source] = JSON.stringify(last.content).match(/\[doc:\w{8}\]/)!;
  return `The warranty does **not** cover bulbs ${source}.`;
};

// "money" and "refund" mean the same
const meaning = (text: string) => [
  /money|refund/i.test(text) ? 1 : -1,
  /deliver/i.test(text) ? 1 : -1,
  0.1,
];

test.describe('@feature:knowledge Knowledge', () => {
  test.setTimeout(180_000);

  test('documents answer in a search, a form, a flow and a chat', async ({
    page,
  }) => {
    const server = await startAiServer(reply, meaning);
    const workspace = seedWorkspace({ samples: true });
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );
    await page.goto(`/orgs/${workspace.org.slug}/guide`);
    const base = new URL(page.url()).pathname.replace(/\/pages\/.*/, '');
    const documents = page.locator('[data-role="document"]');
    const hits = page.locator('[data-role="hit"]');

    workspace.project.slug = base.split('/').at(-1)!;

    await test.step('the examples have texts and a PDF file', async () => {
      await page.goto(`${base}/knowledge`);
      await shot(page, 'knowledge');
      await page.getByRole('link', { name: 'Help for customers' }).click();
      await expect(documents).toHaveCount(3);
      await expect(
        page.locator('[data-role="document"][data-status="ready"]'),
      ).toHaveCount(3, { timeout: 30_000 });
      await shot(page, 'knowledge-documents');
      await page.getByText('warranty.pdf').click();
      await expect(page.locator('[data-role="pieces"]')).toContainText(
        'page 1',
      );
      await shot(page, 'knowledge-document');
    });

    await test.step('a question finds the page of the PDF', async () => {
      await page
        .getByLabel('Try a question')
        .fill('What does the warranty not cover?');
      await page.getByRole('button', { name: 'Search', exact: true }).click();
      await expect(hits.first()).toContainText('warranty.pdf');
      await expect(hits.first()).toContainText('Words');
      await shot(page, 'knowledge-search');
      await page.getByRole('link', { name: 'Back to the documents' }).click();
      await expect(documents).toHaveCount(3);
    });

    await test.step('adds a file, a page and a text', async () => {
      await page.getByTestId('document-add').click();
      const drawer = page.locator('[data-role="add-drawer"]');
      await shot(page, 'knowledge-add-files');
      await drawer.locator('input[type="file"]').setInputFiles({
        name: 'gift-cards.md',
        mimeType: 'text/markdown',
        buffer: Buffer.from('# Gift cards\n\nA gift card works for two years.'),
      });
      await expect(documents).toHaveCount(4);
      await drawer.getByRole('radio', { name: 'Pages' }).click();
      await drawer.getByLabel('Search by name').fill('schedules');
      await shot(page, 'knowledge-add-pages');
      await drawer.locator('#pick-pages li button').first().click();
      await expect(documents).toHaveCount(5);
      await drawer.getByRole('radio', { name: 'Text' }).click();
      await drawer.getByLabel('Title').fill('Opening hours');
      await drawer
        .getByLabel('Text', { exact: true })
        .fill('From 9:00 to 18:00.');
      await shot(page, 'knowledge-add-text');
      await drawer.getByRole('button', { name: 'Add text' }).click();
      await expect(documents).toHaveCount(6);
      await expect(
        page.locator('[data-role="document"][data-status="ready"]'),
      ).toHaveCount(6, { timeout: 30_000 });
      await page.getByRole('link', { name: 'Use it' }).click();
      await expect(page.locator('[data-role="use-drawer"]')).toBeVisible();
      await shot(page, 'knowledge-use');
    });

    await test.step('a form answers without AI', async () => {
      await page.goto(`${base}/forms`);
      await page.getByRole('link', { name: 'What do our rules say?' }).click();
      await page.getByTestId('interface-publish').click();
      const share = page.locator('[data-role="share"] [data-role="url"]');
      await expect(share).toBeVisible();
      await expect(page.locator('[data-role="interface-data"]')).toContainText(
        '3 documents',
      );
      await page.goto(await share.innerText());
      await expect(page.locator('.phx-connected').first()).toBeAttached();
      await page.getByLabel('Question').fill('How many days of holiday?');
      await page.getByTestId('form-send').click();
      await expect(page.getByText('25 days a year')).toBeVisible({
        timeout: 30_000,
      });
      await shot(page, 'knowledge-form');
    });

    await test.step('the step in the editor of a flow', async () => {
      const editor = new FlowEditorPage(page);
      await page.goto(`${base}/flows`);
      await page
        .getByRole('link', { name: 'Search in documents' })
        .first()
        .click();
      await editor.waitForEditor();
      await editor.selectCanvasNode('knowledge');
      await expect(page.getByTestId('flow-prop-query')).toHaveValue(
        '{{input.question}}',
      );
      await shot(page, 'knowledge-step');
    });

    const { form, row } = await connectAiServer(page, workspace, server.url);
    await form.locator('button[type="submit"]').click();
    await expect(row).toBeVisible();

    await test.step('with a provider, the search also knows the meaning', async () => {
      await page.goto(`${base}/knowledge`);
      await page.getByRole('link', { name: 'Help for customers' }).click();
      await expect(documents).toHaveCount(6);
      await page.locator('a[href*="/knowledge/"][href$="/settings"]').click();
      await page.getByRole('radio', { name: 'By words and meaning' }).click();
      await page.getByLabel('Model').fill('local-embeddings');
      await expect(
        page.getByText('Every document is read again'),
      ).toBeVisible();
      await shot(page, 'knowledge-settings');
      await page.getByTestId('collection-save').click();
      await expect(
        page.locator('[data-role="document"][data-status="ready"]'),
      ).toHaveCount(6, { timeout: 30_000 });
      await page.getByLabel('Try a question').fill('money');
      await page.getByRole('button', { name: 'Search', exact: true }).click();
      await expect(hits.first()).toContainText('Returns and refunds');
      await expect(hits.first()).toContainText('Meaning');
      await shot(page, 'knowledge-meaning');
    });

    await test.step('a chat says which documents it used', async () => {
      await page.goto(`${base}/chats`);
      await page.getByRole('link', { name: 'Ask the shop' }).click();
      await page.getByTestId('interface-publish').click();
      const share = page.locator('[data-role="share"] [data-role="url"]');
      await page.goto(await share.innerText());
      await expect(page.locator('.phx-connected').first()).toBeAttached();
      await page.getByText('What does the warranty not cover?').click();
      const sources = page.locator('[data-role="sources"]');
      await expect(sources).toContainText('warranty.pdf', { timeout: 30_000 });
      await expect(page.locator('[data-role="reply"]')).not.toContainText(
        'doc:',
      );
      await shot(page, 'knowledge-chat');
    });

    await test.step('without collections, the screen offers some', async () => {
      await page.goto(`${base}/knowledge`);
      for (const left of [1, 0]) {
        await page.getByRole('button', { name: /^What to do/ }).first().click();
        await page.getByRole('link', { name: 'Delete', exact: true }).first().click();
        await page.locator('#confirm-dialog-accept').click();
        await expect(page.locator('[data-role="thing-card"]')).toHaveCount(
          left,
        );
      }
      await shot(page, 'knowledge-empty');
      await page.getByText('Rules of the company').click();
      await expect(page.getByLabel('Name')).toHaveValue('Rules of the company');
      await page.getByTestId('collection-save').click();
      await expect(page.getByText('No documents yet')).toBeVisible();
      await shot(page, 'knowledge-no-documents');
    });

    server.close();
  });
});
