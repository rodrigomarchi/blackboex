import { test, expect } from '@playwright/test';
import { seedWorkspace, Webhook } from '../../helpers/workspace';
import { EnvVarsPage } from '../../pages/EnvVarsPage';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:env-vars Project Env Vars', () => {
  test('applies created, updated, and deleted env vars to real flow executions', async ({
    page,
  }) => {
    const workspace = seedWorkspace();

    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const flowEditor = new FlowEditorPage(page);
    const flow = await flowEditor.createBlankFlow(
      workspace,
      'Env Runtime Flow',
    );
    await flowEditor.addNodeFromPalette('start', { x: 160, y: 180 });
    await flowEditor.addNodeFromPalette('elixir_code', { x: 420, y: 180 });
    await flowEditor.addNodeFromPalette('end', { x: 680, y: 180 });
    await flowEditor.connectNodes('start', 'elixir_code');
    await flowEditor.connectNodes('elixir_code', 'end');
    await flowEditor.selectCanvasNode('elixir_code');
    await flowEditor.setTextProperty('name', 'Read Env');
    await flowEditor.setCodeProperty(
      'code',
      [
        'value = Map.get(env, "E2E_GREETING", "missing-env")',
        '{%{"env_value" => value}, Map.put(state, "env_value", value)}',
      ].join('\n'),
    );
    await flowEditor.saveDefinition();
    await flowEditor.activateFlow();

    const envVars = new EnvVarsPage(page);
    await envVars.open(workspace);
    await envVars.create('E2E_GREETING', 'flow-env-initial');

    await expectFlowEnvValue(flowEditor, flow.webhook, 'flow-env-initial');

    await envVars.open(workspace);
    await envVars.update('E2E_GREETING', 'flow-env-updated');
    await expectFlowEnvValue(flowEditor, flow.webhook, 'flow-env-updated');

    await envVars.open(workspace);
    await envVars.delete('E2E_GREETING');
    await expectFlowEnvValue(flowEditor, flow.webhook, 'missing-env');
  });
});

async function expectFlowEnvValue(
  editor: FlowEditorPage,
  webhook: Webhook,
  expected: string,
) {
  const response = await editor.callWebhook(webhook, {});
  expect(response.status()).toBe(200);
  const body = await response.json();
  expect(body.output.env_value).toBe(expected);
}
