import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:flows Flows', () => {
  test('keeps the run drawer open and says what is wrong in each field', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new FlowEditorPage(page);
    await editor.createTemplateFlow(workspace, 'All Nodes Demo', 'All Node Matrix');

    await page.getByTestId('flow-action-run').click();
    await expect(editor.runDrawer).toBeVisible();
    await page.locator('#run-name').fill('');
    await page.locator('#run-email').fill('nobody');
    await page.getByTestId('flow-run-execute').click();

    await expect(page.locator('#run-name-error')).toHaveText('Is required');
    await expect(page.locator('#run-email-error')).toContainText('valid email');
    await expect(editor.runDrawer).toBeVisible();
  });
});
