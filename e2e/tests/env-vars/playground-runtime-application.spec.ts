import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { EnvVarsPage } from '../../pages/EnvVarsPage';
import { LoginPage } from '../../pages/LoginPage';
import { PlaygroundEditorPage } from '../../pages/PlaygroundEditorPage';

test.describe('@feature:env-vars Project Env Vars', () => {
  test('applies created, updated, and deleted env vars to real playground executions', async ({
    page,
  }) => {
    const workspace = seedWorkspace();

    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const envVars = new EnvVarsPage(page);
    await envVars.open(workspace);
    await envVars.create('E2E_GREETING', 'hello-from-env');

    const editor = new PlaygroundEditorPage(page);
    await editor.openProjectPlaygrounds(workspace);
    await editor.replaceCode('IO.puts(env["E2E_GREETING"] || "missing-env")');
    const playgroundSlug = editor.currentPlaygroundSlug();
    await editor.runCode();
    await expect(editor.outputPanel).toContainText('hello-from-env');

    await envVars.open(workspace);
    await envVars.update('E2E_GREETING', 'updated-from-env');

    await editor.openPlayground(workspace, playgroundSlug);
    await editor.runCode();
    await expect(editor.outputPanel).toContainText('updated-from-env');
    await expect(editor.outputPanel).not.toContainText('hello-from-env');

    await envVars.open(workspace);
    await envVars.delete('E2E_GREETING');

    await editor.openPlayground(workspace, playgroundSlug);
    await editor.runCode();
    await expect(editor.outputPanel).toContainText('missing-env');
    await expect(editor.outputPanel).not.toContainText('updated-from-env');
  });
});
