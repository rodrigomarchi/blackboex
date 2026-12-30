import { test, expect } from '@playwright/test';
import { flowNodeTypes } from '../../helpers/flowDefinitions';
import { addAiApprovalAndTableNodes, addDebugAndFailNodes } from '../../helpers/flowUiBuilders';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:flows Flows', () => {
  test('shows every node type in the palette, canvas, JSON preview, and save flow', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new FlowEditorPage(page);
    await editor.createTemplateFlow(workspace, 'All Nodes Demo', 'All Node Matrix');
    await addDebugAndFailNodes(editor);
    await addAiApprovalAndTableNodes(editor);

    await editor.expectPaletteNodeTypes(flowNodeTypes);
    await editor.expectCanvasNodeTypes(flowNodeTypes);

    await editor.openJsonPreview();
    const jsonPreview = await editor.jsonPreviewValue();
    for (const nodeType of flowNodeTypes) {
      expect(jsonPreview).toContain(`"type": "${nodeType}"`);
    }

    await editor.closeJsonPreview();
    await editor.saveDefinition();
  });
});
