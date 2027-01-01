import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';
import { PageEditorPage } from '../../pages/PageEditorPage';

test.describe('@feature:pages Pages', () => {
  test('a new page opens in its editor', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new PageEditorPage(page);
    await editor.createBlankPage(workspace);

    await expect(editor.titleInput).toHaveValue('Untitled');
    await expect(editor.editor).toBeVisible();
    await expect(editor.saveIndicator).toBeVisible();
  });
});
