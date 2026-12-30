import { FlowEditorPage } from '../pages/FlowEditorPage';
import { SeededFlow, SeededWorkspace } from './workspace';

export async function createNotificationSubFlow(
  editor: FlowEditorPage,
  workspace: SeededWorkspace,
) {
  const flow = await editor.createTemplateFlow(
    workspace,
    'Notification Sub-Flow',
    'Notification Worker',
  );
  await editor.activateFlow();

  return {
    ...flow,
    status: 'active',
    webhookPath: await editor.webhookPath(),
  } satisfies SeededFlow;
}

export async function createConfiguredAllNodesDemo(
  editor: FlowEditorPage,
  workspace: SeededWorkspace,
  notificationFlowId: string,
  name = 'All Node Matrix',
) {
  const flow = await editor.createTemplateFlow(workspace, 'All Nodes Demo', name);

  await editor.selectCanvasNode('http_request');
  await editor.setTextProperty('url', 'http://127.0.0.1:4003/health/startup');

  await editor.selectCanvasNode('delay');
  await editor.setTextProperty('duration_ms', '5');

  await editor.selectCanvasNode('sub_flow');
  await editor.setSelectProperty('flow_id', notificationFlowId);

  await editor.saveDefinition();
  await editor.activateFlow();

  return {
    ...flow,
    status: 'active',
    webhookPath: await editor.webhookPath(),
  } satisfies SeededFlow;
}

export async function addDebugAndFailNodes(editor: FlowEditorPage) {
  await editor.addNodeFromPalette('debug', { x: 180, y: 120 });
  await editor.addNodeFromPalette('fail', { x: 360, y: 120 });
  await editor.selectCanvasNode('fail', 'Fail');
  await editor.setCodeProperty('message', '"Palette validation failure"');
}

export async function addAiApprovalAndTableNodes(editor: FlowEditorPage) {
  await editor.addNodeFromPalette('ai', { x: 180, y: 260 });
  await editor.addNodeFromPalette('approval', { x: 420, y: 260 });
  await editor.addNodeFromPalette('table', { x: 180, y: 520 });
  await editor.selectCanvasNode('ai');
  await editor.setTextProperty('instructions', 'Greet the person');
}
