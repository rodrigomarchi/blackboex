import { test, expect } from '@playwright/test';
import {
  createConfiguredAllNodesDemo,
  createNotificationSubFlow,
} from '../../helpers/flowUiBuilders';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:flows Flows', () => {
  test('runs the active flow through the public webhook and surfaces the execution in history', async ({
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
        name: 'Webhook User',
        needs_approval: false,
        items: ['one', 'two'],
      },
    });
    expect(response.status()).toBe(200);
    const body = await response.json();
    expect(body.output.greeting).toBe('Hello, Webhook User!');

    await editor.openFlow(workspace, flow);
    await editor.openHistory();
    await editor.selectFirstExecution();

    await editor.expectExecutionStatus('completed');
    await expect(editor.executionsDrawer).toContainText('Hello, Webhook User!');
    await editor.expectTimelineNodes([
      'Start',
      'Prepare Greeting',
      'Needs Approval?',
      'Fetch External Data',
      'Brief Delay',
      'Send Notification',
      'End (Auto-Approved)',
    ]);
  });
});
