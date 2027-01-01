import { readFileSync, writeFileSync } from 'node:fs';
import { expect, test } from '@playwright/test';
import { shot } from '../../helpers/shots';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:flow-copies Copies of a flow', () => {
  test.setTimeout(120_000);

  test('goes to another project with all it needs, is updated there, and travels in a file', async ({
    page,
  }, testInfo) => {
    await page.setViewportSize({ width: 1440, height: 1000 });
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );
    const org = `/orgs/${workspace.org.slug}`;
    const here = `${org}/projects/${workspace.project.slug}`;
    const editor = new FlowEditorPage(page);
    const items = page.locator('[data-role="plan-item"]');

    await test.step('a project to send it to', async () => {
      await page.goto(`${org}/projects/new`);
      await page.getByLabel('Name').fill('Production');
      await page.keyboard.press('Enter');
      await page.waitForURL(/projects\/production/);
    });

    await editor.createTemplateFlow(
      workspace,
      'Webhook Idempotent',
      'Payments',
      undefined,
      'API Infrastructure',
    );

    await test.step('makes a copy here', async () => {
      await page.getByTestId('flow-action-copy').click();
      await page.waitForURL(/copy/);
      await shot(page, 'copy-here');
      await page.getByLabel('Name of the copy').fill('Payments 2');
      await page.getByTestId('flow-duplicate').click();
      await page.waitForURL(/edit/);
      await expect(page.getByRole('heading', { name: 'Payments 2' })).toBeVisible();
    });

    await test.step('sends it with its table', async () => {
      await page.getByTestId('flow-action-copy').click();
      await page.getByRole('radio', { name: 'To another project' }).click();
      await shot(page, 'copy-choose-project');
      await page.locator('#project-picker').getByRole('button', { name: 'Production' }).click();
      await expect(items).toHaveCount(2);
      await shot(page, 'copy-plan-new');
      await page.getByTestId('flow-send').click();
      await expect(page.locator('[data-role="transfer-done"]')).toContainText('Production has it');
      await shot(page, 'copy-sent');
    });

    await test.step('a change goes there as a new version', async () => {
      await page.getByTitle('Back to the flow').click();
      await editor.selectCanvasNode('elixir_code');
      await editor.setTextProperty('name', 'Read the id of the payment');
      await editor.saveDefinition();
      await page.getByTestId('flow-action-copy').click();
      await page.getByRole('radio', { name: 'To another project' }).click();
      await page.locator('#project-picker').getByRole('button', { name: 'Production' }).click();
      const changed = page.locator('[data-role="plan-item"][data-action="update"]');
      await expect(changed).toHaveCount(1);
      await changed.locator('summary').click();
      await expect(changed).toContainText('Read the id of the payment');
      await shot(page, 'copy-plan-changes');
      await page.getByTestId('flow-send').click();
      await page.getByRole('link', { name: 'Open it in Production' }).click();
      await page.waitForURL(/production.*edit/);
      await page.getByTestId('flow-action-versions').click();
      await expect(page.locator('[data-origin="copied"]')).toHaveCount(1);
      await shot(page, 'copy-versions');
    });

    await test.step('a file brings it to a project', async () => {
      await page.goto(`${here}/flows`);
      await shot(page, 'flows-list');
      const card = page
        .locator('[data-role="thing-card"]')
        .filter({ hasText: 'Payments 2' });
      await card.getByRole('button', { name: /^What to do/ }).click();
      await card.getByRole('link', { name: 'Copy', exact: true }).click();
      await page.getByRole('radio', { name: 'To a file' }).click();
      await shot(page, 'copy-file');
      const download = page.waitForEvent('download');
      await page.getByTestId('flow-export').click();
      const file = testInfo.outputPath('payments.json');
      await (await download).saveAs(file);

      // Somebody uses it with an address and a token that this project does not have
      const content = JSON.parse(readFileSync(file, 'utf8'));
      content.flows[0].slug = 'from-a-file';
      content.main = 'from-a-file';
      content.flows[0].name = 'From a file';
      content.flows[0].definition.nodes[1].data.code += '\n# {{env.PAYMENTS_TOKEN}}';
      writeFileSync(file, JSON.stringify(content));

      await page.goto(`${here}/flows/import`);
      await shot(page, 'import-empty');
      await page.locator('#import-form input[type=file]').setInputFiles(file);
      await expect(items).toHaveCount(2);
      await expect(page.locator('[data-role="missing-env"]')).toContainText('PAYMENTS_TOKEN');
      await shot(page, 'import-plan');
      await page.getByTestId('flow-import').click();
      await expect(page.locator('[data-role="transfer-done"]')).toBeVisible();
      await page.getByRole('link', { name: 'Open From a file' }).click();
      await page.waitForURL(/edit/);
    });
  });
});
