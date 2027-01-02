import { test, expect } from '@playwright/test';
import { connectAiServer, startAiServer } from '../../helpers/aiServer';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:integrations Local LLM server', () => {
  test('sends the options and headers of the integration', async ({ page }) => {
    const server = await startAiServer(({ body }) => (body.tools ? { word: 'ok' } : 'ok'));

    try {
      const workspace = seedWorkspace();
      await new LoginPage(page).loginWithPassword(workspace.email, workspace.password);
      const { form, row } = await connectAiServer(page, workspace, server.url);

      await form.getByLabel(/headers/i).fill('X-Team: blue');
      await form.getByText('Generation', { exact: true }).click();
      await form.getByLabel('Temperature', { exact: true }).fill('0.3');
      await form.getByRole('button', { name: 'Save' }).click();

      await expect(row).toContainText('My server');
      await expect(row).toContainText('1 option set');
      await row.getByRole('button', { name: 'Test' }).click();
      // It tries a text, a tool and an answer with fields
      await expect(row).toContainText('Connection OK');

      expect(server.requests).toHaveLength(3);
      expect(server.requests[0].path).toBe('/v1/chat/completions');
      expect(server.requests[0].headers['x-team']).toBe('blue');
      expect(server.requests[0].body).toMatchObject({ model: 'local-model', temperature: 0.3 });
    } finally {
      server.close();
    }
  });
});
