import { test, expect } from '@playwright/test';
import {
  allNodeMatrixDefinition,
  flowNodeLabels,
  flowNodeTypes,
  notificationFlowDefinition,
} from '../../helpers/flowDefinitions';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:flows Flows', () => {
  test('shows every node type in the palette, canvas, JSON preview, and save flow', async ({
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

    await editor.expectPaletteNodeTypes(flowNodeTypes);
    await editor.expectCanvasNodeLabels(flowNodeLabels);

    await editor.openJsonPreview();
    const jsonPreview = await editor.jsonPreviewValue();
    for (const nodeType of flowNodeTypes) {
      expect(jsonPreview).toContain(`"type": "${nodeType}"`);
    }

    await editor.closeJsonPreview();
    await editor.saveDefinition();
  });
});
