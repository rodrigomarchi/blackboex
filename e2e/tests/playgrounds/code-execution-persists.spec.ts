import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';
import { PlaygroundEditorPage } from '../../pages/PlaygroundEditorPage';

test.describe('@feature:playgrounds Playgrounds', () => {
  test('code execution saves output, history, and latest code after reload', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new PlaygroundEditorPage(page);
    await editor.openProjectPlaygrounds(workspace);

    await editor.replaceCode(
      'IO.puts("hello from playground e2e")\nEnum.sum([1, 2, 3])',
    );
    await editor.runCode();

    await expect(editor.outputPanel).toContainText('Done');
    await expect(editor.outputPanel).toContainText('hello from playground e2e');
    await expect(editor.outputPanel).toContainText('6');
    await expect(editor.historySidebar).toContainText('#1');

    await page.reload();
    await editor.waitForEditor();

    await expect(editor.codeContent).toContainText('hello from playground e2e');
    await expect(editor.outputPanel).toContainText('hello from playground e2e');
    await expect(editor.historySidebar).toContainText('#1');
  });
});
