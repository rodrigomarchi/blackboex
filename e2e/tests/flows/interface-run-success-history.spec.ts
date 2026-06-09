import { test, expect } from '@playwright/test';
import {
  createConfiguredAllNodesDemo,
  createNotificationSubFlow,
} from '../../helpers/flowUiBuilders';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:flows Flows', () => {
  test('runs the success branch from the editor and records output plus node history', async ({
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
    await editor.openFlow(workspace, flow);
    await editor.runFromDrawer({
      name: 'Rodrigo',
      needs_approval: false,
      items: ['alpha', 'beta'],
    });

    await editor.expectExecutionStatus('completed');
    await expect(editor.executionsDrawer).toContainText('Hello, Rodrigo!');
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
