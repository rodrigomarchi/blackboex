import { readFileSync } from 'node:fs';
import { test, expect, Page } from '@playwright/test';
import { shot } from '../../helpers/shots';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

const rows = (page: Page) => page.locator('[data-role="table-row"]');

test.describe('@feature:tables Tables', () => {
  test.setTimeout(90_000);

  test('a person makes a table, and a flow writes and reads the same rows', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );
    const base = `/orgs/${workspace.org.slug}/projects/${workspace.project.slug}`;

    await page.goto(`${base}/tables`);
    await expect(page.getByText('Keep data in your project')).toBeVisible();
    await shot(page, 'tables-empty');

    // From a starting point, with one more column
    await page.getByRole('link', { name: /^Customers/ }).click();
    await page.getByRole('button', { name: 'Add column' }).click();
    await expect(page.locator('[data-role="column"]')).toHaveCount(5);
    const added = page.locator('[data-role="column"]').last();
    await added.getByLabel('Name of the column').fill('Último pedido');
    await added.getByLabel('Name of the column').blur();
    await expect(added.getByLabel('Name of the column')).toHaveValue(
      'ultimo_pedido',
    );
    await added.getByLabel('Type of the column').selectOption('number');
    await expect(page.locator('[data-role="preview"]')).toContainText('128.5');
    await shot(page, 'tables-columns');
    await page.getByTestId('table-save').click();
    await expect(page.getByText('No rows yet')).toBeVisible();
    await shot(page, 'tables-no-rows');

    // By hand
    await page.getByTestId('row-new').click();
    const drawer = page.locator('[data-role="row-drawer"]');
    await drawer.getByLabel('Email').fill('ana@example.com');
    await page.getByTestId('row-save').click();
    await expect(drawer).toContainText('Is required');
    await shot(page, 'tables-row-error');
    await drawer.getByLabel('Name').fill('Ana Lima');
    await drawer.getByLabel('Plan').selectOption('Pro');
    await drawer.getByLabel('Customer since').fill('2026-03-14');
    await page.getByTestId('row-save').click();
    await expect(page.getByText('Row added.')).toBeVisible();
    await expect(rows(page)).toHaveCount(1);

    // From a file
    await page.getByRole('link', { name: 'Import' }).click();
    const csv = [
      'name,email,plan,customer_since,ultimo_pedido',
      'Leo Costa,leo@example.com,Free,2026-01-02,80',
      'Bia Souza,bia@example.com,Enterprise,2025-11-20,1200.5',
      'Caio Reis,caio@example.com,Pro,2026-02-10,',
    ].join('\n');
    await page.locator('#import-form input[type="file"]').setInputFiles({
      name: 'customers.csv',
      mimeType: 'text/csv',
      buffer: Buffer.from(csv),
    });
    await expect(page.locator('[data-role="file-name"]')).toHaveText(
      'customers.csv',
    );
    await shot(page, 'tables-import');
    await page
      .locator('#import-form')
      .getByRole('button', { name: 'Import' })
      .click();
    await expect(rows(page)).toHaveCount(4);

    // Order, condition and search
    await page.getByRole('link', { name: /Ultimo pedido/ }).click();
    await expect(rows(page).first()).toContainText('Leo Costa');
    await page.getByRole('button', { name: 'Add condition' }).click();
    const filters = page.locator('#table-filters');
    await filters.getByLabel('Column').selectOption('plan');
    await filters.locator('select[name$="[value]"]').selectOption('Pro');
    await expect(rows(page)).toHaveCount(2);
    await rows(page).filter({ hasText: 'Ana Lima' }).click();
    await expect(drawer.getByLabel('Name')).toHaveValue('Ana Lima');
    await shot(page, 'tables-rows');
    await filters.getByRole('button').click();
    await page.getByLabel('Search').fill('bia@');
    await expect(rows(page)).toHaveCount(1);

    const downloading = page.waitForEvent('download');
    await page.getByTestId('table-export').click();
    const file = await (await downloading).path();
    expect(readFileSync(file, 'utf8')).toContain(
      'Bia Souza,bia@example.com,Enterprise',
    );

    await page.getByRole('link', { name: 'Use it' }).click();
    await expect(page.locator('[data-role="use-drawer"]')).toContainText(
      'table_find("customers"',
    );
    await shot(page, 'tables-use');

    // A flow that writes in it
    const editor = new FlowEditorPage(page);
    const flow = await editor.createBlankFlow(workspace, 'New customers');
    await editor.addNodeFromPalette('start', { x: 120, y: 180 });
    await editor.addNodeFromPalette('table', { x: 380, y: 180 });
    await editor.addNodeFromPalette('end', { x: 640, y: 180 });
    await editor.connectNodes('start', 'table');
    await editor.connectNodes('table', 'end');
    await editor.selectCanvasNode('table');
    const table = editor.propertiesDrawer;
    await table
      .getByTestId('flow-prop-table_id')
      .selectOption({ label: 'Customers' });
    await table.getByRole('radio', { name: 'Change' }).click();
    await table.getByRole('button', { name: 'Add condition' }).click();
    await table.getByLabel('Column').selectOption('email');
    await table.getByLabel('Value', { exact: true }).fill('{{input.email}}');
    await shot(page, 'tables-node-update');
    await table.getByRole('radio', { name: 'Add' }).click();
    await table.getByTestId('flow-table-value-name').fill('{{input.name}}');
    await table.getByTestId('flow-table-value-email').fill('{{input.email}}');
    await table.getByTestId('flow-table-value-plan').fill('Free');
    await page.waitForTimeout(600);
    await shot(page, 'tables-node-insert');
    await editor.saveDefinition();
    await editor.activateFlow();

    const response = await editor.callWebhook(flow.webhook, {
      name: 'Eva Prado',
      email: 'eva@example.com',
    });
    expect((await response.json()).output).toMatchObject({
      name: 'Eva Prado',
      plan: 'Free',
    });
    expect(flow.name).toBe('New customers');

    await page.goto(`${base}/tables`);
    await expect(page.locator('[data-role="row-count"]')).toHaveText('5 rows');
    await shot(page, 'tables-list');
    await page.getByRole('link', { name: 'Customers', exact: true }).click();
    await expect(rows(page).first()).toContainText('Eva Prado');
  });
});
