import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';
import { PageEditorPage } from '../../pages/PageEditorPage';

test.describe('@feature:pages Pages', () => {
  test('title and markdown content persist after reload', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new PageEditorPage(page);
    await editor.createBlankPage(workspace);

    await editor.renameTitle('Updated Release Notes');
    await editor.replaceContent('Browser saved content');
    await expect(page.getByText('Saved', { exact: true })).toBeVisible();

    await page.reload();
    await editor.waitForEditor();

    await expect(editor.titleInput).toHaveValue('Updated Release Notes');
    await expect(editor.editor).toContainText('Browser saved content');
  });
});
