import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:flows Flows', () => {
  test('creates a flow from a template and opens the editor', async ({ page }) => {
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new FlowEditorPage(page);
    await editor.openFlowsIndex(workspace);

    await page.getByTestId('flow-index-create').click();
    await page.getByText('Hello World').click();
    await page.locator('input[name="name"]').fill('Template Smoke Flow');
    await page.getByTestId('flow-create-submit').click();

    await expect(page).toHaveURL(/\/flows\/[^/]+\/edit$/);
    await editor.waitForEditor();
    await expect(page.getByRole('heading', { name: 'Template Smoke Flow' })).toBeVisible();
  });
});
