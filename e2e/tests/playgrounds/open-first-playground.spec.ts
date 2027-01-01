import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';
import { PlaygroundEditorPage } from '../../pages/PlaygroundEditorPage';

test.describe('@feature:playgrounds Playgrounds', () => {
  test('a new playground opens in its editor', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new PlaygroundEditorPage(page);
    await editor.createBlankPlayground(workspace);

    await expect(page).toHaveURL(/\/playgrounds\/untitled-[a-z0-9]{6}\/edit$/);
    await expect(editor.pageTitle('Untitled')).toBeVisible();
    await expect(editor.editorRoot).toBeVisible();
    await expect(editor.outputPanel).toContainText(
      'Click Run or press Cmd+Enter to execute.',
    );
    await expect(editor.historySidebar).toContainText('No runs yet');
  });
});
