import { test, expect } from '@playwright/test';
import { shot } from '../../helpers/shots';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:flows Flows', () => {
  test.setTimeout(90_000);

  test('filters the history, changes the page, and chooses for how long to keep it', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    await page.setViewportSize({ width: 1440, height: 900 });
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new FlowEditorPage(page);
    const flow = await editor.createTemplateFlow(
      workspace,
      'Hello World',
      'Greeter',
    );
    await editor.activateFlow();
    for (let run = 0; run < 27; run++) {
      const input = run === 0 ? {} : { name: 'Ana', email: 'ana@example.com' };
      await editor.callWebhook(flow.webhook, input);
    }

    await editor.openHistory();
    const history = editor.executionsDrawer;
    const rows = history.getByTestId('flow-execution-row');
    await expect(page).toHaveURL(/\?history=all$/);
    await expect(rows).toHaveCount(25);
    await expect(history.locator('[data-filter="failed"]')).toContainText('1');
    await shot(page, 'history-all');

    await history.getByRole('link', { name: 'Next' }).click();
    await expect(rows).toHaveCount(2);

    await history.locator('[data-filter="failed"]').click();
    await expect(rows).toHaveCount(1);
    await shot(page, 'history-failed');

    // One run and back, to the same filter. A reload also keeps it
    await rows.first().click();
    await editor.expectExecutionStatus('Failed');
    await history.getByTitle('Back').click();
    await expect(page).toHaveURL(/\?history=failed$/);
    await page.reload();
    await expect(rows).toHaveCount(1);
    await history.locator('[data-filter="waiting"]').click();
    await expect(history).toContainText('Nothing waits');
    await shot(page, 'history-nothing-waits');

    // For how long: the drawer takes to the settings of the project
    await history.locator('[data-role="history-days"]').click();
    await expect(page).toHaveURL(/\/settings\/general$/);
    await expect(page.locator('[data-role="history-usage"]')).toContainText('27');
    await page.getByRole('radio', { name: '30 days' }).click();
    await expect(page.getByRole('radio', { name: '30 days' })).toBeChecked();
    await shot(page, 'history-settings');
    await page.getByRole('button', { name: 'Save Changes' }).click();
    await expect(page.getByText('Project updated successfully')).toBeVisible();
    await page.reload();
    await expect(page.getByRole('radio', { name: '30 days' })).toBeChecked();
  });
});
