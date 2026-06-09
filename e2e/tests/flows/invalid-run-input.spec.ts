import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:flows Flows', () => {
  test('keeps the run drawer open and reports invalid JSON before execution', async ({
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
    await editor.replaceRunInput('{"name":');
    await page.getByTestId('flow-run-execute').click();

    await expect(editor.runDrawer).toContainText('Invalid JSON');
    await expect(editor.runDrawer).toBeVisible();
  });
});
