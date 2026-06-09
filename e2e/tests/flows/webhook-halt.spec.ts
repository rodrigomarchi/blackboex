import { test, expect } from '@playwright/test';
import {
  createConfiguredAllNodesDemo,
  createNotificationSubFlow,
} from '../../helpers/flowUiBuilders';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:flows Flows', () => {
  test('halts at webhook_wait through the public webhook and shows the halted execution', async ({
    page,
  }) => {
    const workspace = seedWorkspace();

    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new FlowEditorPage(page);
    const notification = await createNotificationSubFlow(editor, workspace);
    const flow = await createConfiguredAllNodesDemo(
      editor,
      workspace,
      notification.id,
    );

    const response = await page.request.post(flow.webhookPath, {
      data: {
        name: 'Waiting User',
        needs_approval: true,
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

    await editor.openFlow(workspace, flow);
    await editor.openHistory();
    await editor.selectFirstExecution();

    await editor.expectExecutionStatus('halted');
    await editor.expectTimelineNodes([
      'Start',
      'Prepare Greeting',
      'Needs Approval?',
      'Wait For Approval',
    ]);
  });
});
