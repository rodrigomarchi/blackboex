import { createServer, IncomingHttpHeaders } from 'node:http';
import { AddressInfo } from 'node:net';
import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { IntegrationsPage } from '../../pages/IntegrationsPage';
import { LoginPage } from '../../pages/LoginPage';

type Received = {
  path?: string;
  headers: IncomingHttpHeaders;
  body: Record<string, unknown>;
};

// An OpenAI-compatible server, so the real client runs with no key and no network
async function startServer(received: Received[]) {
  const server = createServer((request, response) => {
    let body = '';
    request.on('data', (chunk) => (body += chunk));
    request.on('end', () => {
      received.push({ path: request.url, headers: request.headers, body: JSON.parse(body) });
      response.writeHead(200, { 'content-type': 'application/json' });
      response.end(
        JSON.stringify({
          id: '1',
          model: 'local-model',
          choices: [
            { index: 0, message: { role: 'assistant', content: 'ok' }, finish_reason: 'stop' },
          ],
          usage: { prompt_tokens: 3, completion_tokens: 1, total_tokens: 4 },
        }),
      );
    });
  });

  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
  return { server, port: (server.address() as AddressInfo).port };
}

test.describe('@feature:integrations Local LLM server', () => {
  test('sends the options and headers of the integration', async ({ page }) => {
    const received: Received[] = [];
    const { server, port } = await startServer(received);

    try {
      const workspace = seedWorkspace();
      await new LoginPage(page).loginWithPassword(workspace.email, workspace.password);
      const integrations = new IntegrationsPage(page);
      await integrations.open(workspace);

      const form = page.locator('#llm-integration-form');
      await form.locator('#integration_provider').selectOption('vllm');
      await form.getByLabel('Name (optional)').fill('My server');
      await form.getByLabel('Model', { exact: true }).fill('local-model');
      await form.getByLabel('Base URL', { exact: true }).fill(`http://127.0.0.1:${port}/v1`);
      await form.getByLabel(/headers/i).fill('X-Team: blue');
      await form.getByText('Generation', { exact: true }).click();
      await form.getByLabel('Temperature', { exact: true }).fill('0.3');
      await form.getByRole('button', { name: 'Save' }).click();

      const row = integrations.row('vllm');
      await expect(row).toContainText('My server');
      await expect(row).toContainText('1 option set');
      await row.getByRole('button', { name: 'Test' }).click();
      await expect(row).toContainText('Connection OK');

      expect(received).toHaveLength(1);
      expect(received[0].path).toBe('/v1/chat/completions');
      expect(received[0].headers['x-team']).toBe('blue');
      expect(received[0].body).toMatchObject({ model: 'local-model', temperature: 0.3 });
    } finally {
      server.close();
    }
  });
});
