import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:flows Flows', () => {
  test('fails through the public webhook and exposes the failed execution in history', async ({
    page,
  }) => {
    const workspace = seedWorkspace();

    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new FlowEditorPage(page);
    const flow = await editor.createTemplateFlow(
      workspace,
      'Advanced Features',
      'Validation Failure Flow',
      workspace.project,
      'Advanced',
    );
    await editor.activateFlow();

    // Nothing runs without the secret of the flow
    const refused = await page.request.post(flow.webhook.path, { data: {} });
    expect(refused.status()).toBe(401);

    const response = await editor.callWebhook(flow.webhook, {
      name: 'Failure User',
      strict_mode: true,
    });
    expect(response.status()).toBe(422);
    const body = await response.json();
    expect(body.error).toContain('Validation failed');

    await editor.openFlow(workspace, flow);
    await editor.openHistory();
    await editor.selectFirstExecution();

    await editor.expectExecutionStatus('Failed');
    await expect(page.getByTestId('flow-execution-error')).toContainText(
      'Validation failed',
    );
    await editor.expectTimelineNodes([
      'Start',
      'Log Input',
      'Validate Data',
      'Route by Validity',
      'Validation Failed',
    ]);
  });
});
