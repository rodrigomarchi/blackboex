import { test, expect } from '@playwright/test';
import {
  allNodeMatrixDefinition,
  notificationFlowDefinition,
} from '../../helpers/flowDefinitions';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:flows Flows', () => {
  test('runs the active flow through the public webhook and surfaces the execution in history', async ({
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
        name: 'Webhook User',
        mode: 'success',
        items: ['one', 'two'],
      },
    });
    expect(response.status()).toBe(200);
    const body = await response.json();
    expect(body.output.greeting).toBe('Hello, Webhook User!');
    expect(body.output.processed_items).toEqual(['ONE', 'TWO']);
    expect(body.output.notification.message).toBe(
      'Notification via email: Hello, Webhook User!',
    );

    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new FlowEditorPage(page);
    await editor.openFlow(workspace, flow);
    await editor.openHistory();
    await editor.selectFirstExecution();

    await editor.expectExecutionStatus('completed');
    await expect(editor.executionsDrawer).toContainText('Hello, Webhook User!');
    await expect(editor.executionsDrawer).toContainText('ONE');
    await expect(editor.executionsDrawer).toContainText('TWO');
  });
});
