import { test, expect } from '@playwright/test';
import {
  allNodeMatrixDefinition,
  notificationFlowDefinition,
} from '../../helpers/flowDefinitions';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:flows Flows', () => {
  test('fails through the public webhook and exposes the failed execution in history', async ({
    page,
  }) => {
    const workspace = seedWorkspace({
      flows: [
        {
          key: 'notification',
          name: 'Notification Worker',
          definition: notificationFlowDefinition(),
          activate: true,
        },
        {
          key: 'matrix',
          name: 'All Node Matrix',
          definition: allNodeMatrixDefinition(),
          activate: true,
        },
      ],
    });
    const flow = workspace.flows.find(({ name }) => name === 'All Node Matrix');
    if (!flow) throw new Error('Expected seeded All Node Matrix flow.');

    const response = await page.request.post(flow.webhookPath, {
      data: {
        name: 'Failure User',
        mode: 'fail',
        items: [],
      },
    });
    expect(response.status()).toBe(422);
    const body = await response.json();
    expect(body.error).toContain('Flow failed intentionally for Failure User');

    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new FlowEditorPage(page);
    await editor.openFlow(workspace, flow);
    await editor.openHistory();
    await editor.selectFirstExecution();

    await editor.expectExecutionStatus('failed');
    await expect(page.getByTestId('flow-execution-error')).toContainText(
      'Flow failed intentionally for Failure User',
    );
    await editor.expectTimelineNodes([
      'Start',
      'Prepare Greeting',
      'Route Mode',
      'Fail Fast',
    ]);
  });
});
