import { test, expect } from '@playwright/test';
import { slashCommands } from '../../helpers/pageContent';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';
import { PageEditorPage } from '../../pages/PageEditorPage';

test.describe('@feature:pages Pages Tiptap editor', () => {
  test('slash command menu exposes every supported insertion type', async ({
    page,
  }) => {
    const workspace = seedWorkspace({
      pages: [{ title: 'Slash Commands', content: '' }],
    });
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new PageEditorPage(page);
    await editor.openPage(workspace, workspace.pages[0].slug);
    await editor.openSlashMenu();

    const menu = page.locator('.slash-command-menu');
    for (const command of slashCommands) {
      await expect(menu).toContainText(command);
    }
  });
});
