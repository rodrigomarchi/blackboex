import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';
import { PlaygroundEditorPage } from '../../pages/PlaygroundEditorPage';

test.describe('@feature:playgrounds Playgrounds', () => {
  test('formatting and manual save persist CodeMirror edits', async ({ page }) => {
    const workspace = seedWorkspace({
      playgrounds: [
        {
          name: 'Formatting Scratch',
          code: 'Enum.map([1,2,3],&(&1*2))',
        },
      ],
    });
    const playground = workspace.playgrounds[0];
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new PlaygroundEditorPage(page);
    await editor.openPlayground(workspace, playground.slug);

    await editor.replaceCode('Enum.map([1,2,3],&(&1*2))');
    await editor.formatCode();
    await expect(editor.codeContent).toContainText(
      'Enum.map([1, 2, 3], &(&1 * 2))',
    );

    await editor.saveCode();
    await page.reload();
    await editor.waitForEditor();

    await expect(editor.codeContent).toContainText(
      'Enum.map([1, 2, 3], &(&1 * 2))',
    );
  });
});
