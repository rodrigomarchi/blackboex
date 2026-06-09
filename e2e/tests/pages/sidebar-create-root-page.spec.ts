import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';
import { PageEditorPage } from '../../pages/PageEditorPage';

test.describe('@feature:pages Pages', () => {
  test('sidebar creates a new root page and navigates to its editor', async ({
    page,
  }) => {
    const workspace = seedWorkspace({
      pages: [{ title: 'Existing Page', content: 'Existing body' }],
    });
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new PageEditorPage(page);
    await editor.openPage(workspace, workspace.pages[0].slug);
    await editor.expandProjectAndPages(workspace.project.name);

    await editor.openCreateRootPageModal();

    await page.getByPlaceholder('Page Title').fill('Sidebar Page');
    await page.getByRole('button', { name: 'Create' }).click();

    await expect(page).toHaveURL(/\/pages\/sidebar-page-[a-z0-9]{6}\/edit$/);
    await expect(editor.titleInput).toHaveValue('Sidebar Page');
    await expect(editor.sidebarTree.getByText('Sidebar Page')).toBeVisible();
  });
});
