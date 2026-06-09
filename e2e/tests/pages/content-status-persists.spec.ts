import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';
import { PageEditorPage } from '../../pages/PageEditorPage';

test.describe('@feature:pages Pages', () => {
  test('title, markdown content, and status persist after reload', async ({
    page,
  }) => {
    const workspace = seedWorkspace({
      pages: [{ title: 'Release Notes', content: 'Original body' }],
    });
    const seededPage = workspace.pages[0];
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new PageEditorPage(page);
    await editor.openPage(workspace, seededPage.slug);

    await editor.renameTitle('Updated Release Notes');
    await editor.replaceContent('Browser saved content');
    await editor.toggleStatusTo('published');

    await page.reload();
    await editor.waitForEditor();

    await expect(editor.titleInput).toHaveValue('Updated Release Notes');
    await expect(editor.editor).toContainText('Browser saved content');
    await expect(page.getByText('published', { exact: true })).toBeVisible();
  });
});
