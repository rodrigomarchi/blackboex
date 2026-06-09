import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';
import { PlaygroundEditorPage } from '../../pages/PlaygroundEditorPage';

test.describe('@feature:playgrounds Playgrounds', () => {
  test('error runs are visible and history can select an earlier successful run', async ({
    page,
  }) => {
    const workspace = seedWorkspace({
      playgrounds: [{ name: 'History Scratch', code: '1 + 1' }],
    });
    const playground = workspace.playgrounds[0];
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new PlaygroundEditorPage(page);
    await editor.openPlayground(workspace, playground.slug);

    await editor.replaceCode('IO.puts("stable result")\n2 + 2');
    await editor.runCode();
    await expect(editor.outputPanel).toContainText('stable result');
    await expect(editor.outputPanel).toContainText('4');

    await editor.replaceCode('raise "playground e2e failure"');
    await editor.runCode();
    await expect(editor.outputPanel).toContainText('Error');
    await expect(editor.outputPanel).toContainText('playground e2e failure');
    await expect(editor.historySidebar).toContainText('#2');

    await editor.selectHistoryRun(1);
    await expect(editor.outputPanel).toContainText('Done');
    await expect(editor.outputPanel).toContainText('stable result');
    await expect(editor.outputPanel).not.toContainText('playground e2e failure');
  });
});
