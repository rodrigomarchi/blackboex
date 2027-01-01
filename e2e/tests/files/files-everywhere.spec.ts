import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { test, expect, Page } from '@playwright/test';
import {
  AiRequest,
  connectAiServer,
  startAiServer,
} from '../../helpers/aiServer';
import { shot } from '../../helpers/shots';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

const samples = resolve(
  __dirname,
  '../../../apps/blackboex/priv/samples/files',
);
const receipt = `${samples}/taxi-receipt.png`;
const invoice = `${samples}/invoice.pdf`;

const data = {
  supplier: 'Green Paper Supplies',
  number: 'GP-2041',
  due_date: '2026-12-31',
  currency: 'GBP',
  total: 594.6,
};

// The model answers with fields for the flow, and with a text for the chat
const reply = ({ body }: AiRequest) =>
  JSON.stringify(body).includes('due_date')
    ? data
    : 'It is the receipt of a taxi, from the airport, for **38.50**.';

const cards = (page: Page) => page.locator('[data-role="file-list"] li');

test.describe('@feature:files Files', () => {
  test.setTimeout(180_000);

  test('files go through forms, chats, flows and tables', async ({
    page,
    browser,
  }) => {
    const server = await startAiServer(reply);
    const workspace = seedWorkspace({ samples: true });
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );
    await page.goto(`/orgs/${workspace.org.slug}/guide`);
    const base = new URL(page.url()).pathname.replace(/\/pages\/.*/, '');
    workspace.project.slug = base.split('/').at(-1)!;
    const visitor = await (await browser.newContext()).newPage();

    await test.step('the screen has the files of the examples', async () => {
      await page.goto(`${base}/files`);
      await expect(cards(page)).toHaveCount(3);
      await shot(page, 'files');
      await page.getByText('taxi-receipt.png').click();
      const drawer = page.locator('[data-role="file-drawer"]');
      await expect(drawer.locator('[data-role="uses"]')).toContainText(
        'Expenses',
      );
      await expect(
        drawer.getByRole('img', { name: 'taxi-receipt.png' }),
      ).toBeVisible();
      await shot(page, 'files-image');

      await page.getByText('invoice.pdf').first().click();
      await expect(drawer.locator('iframe')).toBeVisible();
      await shot(page, 'files-pdf');
    });

    await test.step('somebody adds one, and shares it for a day', async () => {
      await page.locator('#add-files input[type="file"]').setInputFiles({
        name: 'price list.csv',
        mimeType: 'text/csv',
        buffer: Buffer.from('item,price\nLamp,39.50\n'),
      });
      await expect(cards(page)).toHaveCount(4);
      await page.getByText('price list.csv').click();
      const sharing = page.locator('[data-role="sharing"]');
      await sharing.getByText('1 day').click();
      const url = await sharing.locator('[data-role="url"]').innerText();
      await shot(page, 'files-shared');
      const download = await visitor.request.get(url);
      expect(await download.text()).toContain('Lamp');
      expect(download.headers()['content-disposition']).toContain('attachment');
      await sharing.getByRole('button', { name: 'Stop' }).click();
      await expect(sharing.getByText('1 day')).toBeVisible();
      expect((await visitor.request.get(url)).status()).toBe(404);
    });

    await test.step('a form takes a photo and the table keeps it', async () => {
      await page.goto(`${base}/forms`);
      await page.getByRole('link', { name: 'Send a receipt' }).click();
      await page.getByRole('radio', { name: 'Anyone with the link' }).click();
      await page.getByTestId('interface-publish').click();
      const share = page.locator('[data-role="share"] [data-role="url"]');
      await expect(share).toBeVisible();
      await shot(page, 'files-form-design');

      await visitor.goto(await share.innerText());
      await expect(visitor.locator('.phx-connected').first()).toBeAttached();
      await visitor.getByLabel('Description').fill('Taxi to the station');
      await visitor.getByLabel('Amount').fill('38.5');
      await visitor.getByLabel('Day').fill('2026-12-05');
      await visitor.getByTestId('form-send').click();
      await expect(visitor.getByText('Is required')).toBeVisible();
      await shot(visitor, 'files-form-missing');

      // It has the name of an image, and is not one
      const input = visitor.locator('input[type="file"]');
      await input.setInputFiles({
        name: 'fake.png',
        mimeType: 'image/png',
        buffer: Buffer.from('<script>'),
      });
      await visitor.getByTestId('form-send').click();
      await expect(visitor.getByText(/Must be/)).toBeVisible();
      await visitor.getByRole('button', { name: 'Remove fake.png' }).click();
      await input.setInputFiles(receipt);
      await expect(
        visitor.locator('[data-role="chosen-file"] img'),
      ).toBeVisible();
      await shot(visitor, 'files-form-photo');
      await visitor.getByTestId('form-send').click();
      await expect(visitor.getByText('Your receipt is saved.')).toBeVisible();

      await page.goto(`${base}/tables`);
      await page.getByRole('link', { name: 'Expenses', exact: true }).click();
      const rows = page.locator('[data-role="table-row"]');
      await expect(rows).toHaveCount(2, { timeout: 30_000 });
      await expect(rows.locator('[data-role="file"]')).toHaveCount(2);
      await shot(page, 'files-table');
      await rows.first().locator('a[data-phx-link]').first().click();
      await expect(page.locator('[data-role="row-drawer"]')).toContainText(
        'taxi-receipt.png',
      );
      await shot(page, 'files-row');
    });

    await test.step('the AI reads the invoice of a run by hand', async () => {
      const { form, row } = await connectAiServer(page, workspace, server.url);
      await form.locator('button[type="submit"]').click();
      await expect(row).toBeVisible();

      const editor = new FlowEditorPage(page);
      await page.goto(`${base}/flows?q=Invoice`);
      await page.getByRole('link', { name: 'Invoice Reader' }).first().click();
      await editor.waitForEditor();
      await page.getByTestId('flow-action-run').click();
      await editor.runDrawer
        .locator('input[type="file"]')
        .setInputFiles(invoice);
      await expect(editor.runDrawer).toContainText('invoice.pdf');
      await shot(page, 'files-run');
      await page.getByTestId('flow-run-execute').click();
      await expect(editor.executionsDrawer).toContainText(
        'Green Paper Supplies',
        {
          timeout: 30_000,
        },
      );
      await shot(page, 'files-run-result');
      const sent = readFileSync(invoice).toString('base64').slice(0, 200);
      expect(JSON.stringify(server.requests.at(-1)?.body)).toContain(sent);
    });

    await test.step('an HTTP step sends a form with a file', async () => {
      const editor = new FlowEditorPage(page);
      await page.goto(`${base}/flows?q=REST`);
      await page.getByRole('link', { name: 'REST API CRUD' }).first().click();
      await editor.waitForEditor();
      await editor.selectCanvasNode('http_request');
      const body = editor.propertiesDrawer.locator('[data-role="http-body"]');
      await body.getByRole('radio', { name: 'Form' }).click();
      await body.getByRole('button', { name: 'Add field' }).click();
      await body
        .getByRole('textbox', { name: 'Name of field 1' })
        .fill('receipt');
      await body
        .getByRole('textbox', { name: 'Value of field 1' })
        .fill('{{input.receipt}}');
      await body.scrollIntoViewIfNeeded();
      await shot(page, 'files-http-form');
      await body.getByRole('radio', { name: 'A file' }).click();
      await expect(body.getByTestId('flow-prop-body_file')).toBeVisible();
      await shot(page, 'files-http-file');
    });

    await test.step('a chat takes a photo', async () => {
      await page.goto(`${base}/chats`);
      await page.getByRole('link', { name: 'Team assistant' }).click();
      await page.getByTestId('interface-publish').click();
      const share = page.locator('[data-role="share"] [data-role="url"]');
      await page.goto(await share.innerText());
      await expect(page.locator('.phx-connected').first()).toBeAttached();
      await page.locator('input[type="file"]').setInputFiles(receipt);
      await expect(page.locator('[data-role="chosen-file"]')).toBeVisible();
      await page.getByLabel('Message').fill('What is this?');
      await shot(page, 'files-chat-chosen');
      await page.getByLabel('Message').press('Enter');
      await expect(page.getByText('It is the receipt of a taxi')).toBeVisible({
        timeout: 30_000,
      });
      const picture = page.locator('[data-role="turn"] [data-role="file"] img');
      await expect(picture).toHaveJSProperty('naturalWidth', 380);
      await shot(page, 'files-chat');
    });

    server.close();
  });
});
