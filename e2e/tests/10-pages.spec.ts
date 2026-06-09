import { test, expect } from '@playwright/test';
import { LoginPage } from '../pages/LoginPage';
import { PageEditorPage } from '../pages/PageEditorPage';
import { seedWorkspace } from '../helpers/workspace';

test.describe('Pages', () => {
  test('opening /pages creates the first page and loads the real editor', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new PageEditorPage(page);
    await editor.openProjectPages(workspace);

    await expect(editor.titleInput).toHaveValue('Untitled');
    await expect(editor.editor).toBeVisible();
    await expect(editor.saveIndicator).toBeVisible();
  });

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
