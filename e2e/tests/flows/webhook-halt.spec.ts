import { test, expect } from '@playwright/test';
import {
  allNodeMatrixDefinition,
  notificationFlowDefinition,
} from '../../helpers/flowDefinitions';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:flows Flows', () => {
  test('halts at webhook_wait through the public webhook and shows the halted execution', async ({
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
        name: 'Waiting User',
        mode: 'wait',
        items: ['later'],
      },
    });
    expect(response.status()).toBe(200);
    const body = await response.json();
    expect(body.status).toBe('halted');
    expect(body.resume_url).toContain('/resume/approval');

    const statusResponse = await page.request.get(
      `${flow.webhookPath}/executions/${body.execution_id}`,
    );
    expect(statusResponse.status()).toBe(200);
    const statusBody = await statusResponse.json();
    expect(statusBody.data.status).toBe('halted');

    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new FlowEditorPage(page);
    await editor.openFlow(workspace, flow);
    await editor.openHistory();
    await editor.selectFirstExecution();

    await editor.expectExecutionStatus('halted');
    await editor.expectTimelineNodes([
      'Start',
      'Prepare Greeting',
      'Route Mode',
      'Wait For Approval',
    ]);
  });
});
