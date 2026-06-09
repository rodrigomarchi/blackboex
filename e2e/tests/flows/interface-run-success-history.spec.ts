import { test, expect } from '@playwright/test';
import {
  allNodeMatrixDefinition,
  notificationFlowDefinition,
} from '../../helpers/flowDefinitions';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:flows Flows', () => {
  test('runs the success branch from the editor and records output plus node history', async ({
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

    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new FlowEditorPage(page);
    await editor.openFlow(workspace, flow);
    await editor.runFromDrawer({
      name: 'Rodrigo',
      mode: 'success',
      items: ['alpha', 'beta'],
    });

    await editor.expectExecutionStatus('completed');
    await expect(editor.executionsDrawer).toContainText('Hello, Rodrigo!');
    await expect(editor.executionsDrawer).toContainText('ALPHA');
    await expect(editor.executionsDrawer).toContainText('BETA');
    await expect(editor.executionsDrawer).toContainText(
      'Notification via email: Hello, Rodrigo!',
    );
    await editor.expectTimelineNodes([
      'Start',
      'Prepare Greeting',
      'Route Mode',
      'Debug Context',
      'Health Check',
      'Tiny Delay',
      'Process Items',
      'Notify Sub-Flow',
      'End Success',
    ]);
  });
});
