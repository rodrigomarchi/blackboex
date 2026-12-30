import { test, expect } from '@playwright/test';
import {
  addAiApprovalAndTableNodes,
  addDebugAndFailNodes,
  createNotificationSubFlow,
} from '../../helpers/flowUiBuilders';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:flows Flows', () => {
  test.setTimeout(90_000);

  test('edits properties for every supported node type and persists the definition', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new FlowEditorPage(page);
    const notification = await createNotificationSubFlow(editor, workspace);
    await editor.createTemplateFlow(workspace, 'All Nodes Demo', 'All Node Matrix');
    await addDebugAndFailNodes(editor);
    await addAiApprovalAndTableNodes(editor);

    await editor.selectCanvasNode('start');
    await editor.setTextProperty('name', 'Edited Start');
    await editor.setTextProperty('description', 'Edited start description');
    await editor.setSelectProperty('execution_mode', 'sync');
    await editor.setTextProperty('timeout_ms', '45000');

    await editor.selectCanvasNode('elixir_code');
    await editor.setTextProperty('name', 'Edited Code');
    await editor.setTextProperty('description', 'Edited code description');
    await editor.setCodeProperty(
      'code',
      [
        'greeting = "Edited hello, #{input["name"]}!"',
        'items = input["items"] || []',
        '{input, state |> Map.put("greeting", greeting) |> Map.put("items", items)}',
      ].join('\n'),
    );
    await editor.setTextProperty('timeout_ms', '7000');
    await editor.setCodeProperty('undo_code', ':ok');

    await editor.selectCanvasNode('condition');
    await editor.setTextProperty('name', 'Edited Router');
    await editor.setTextProperty('description', 'Edited condition description');
    await editor.setCodeProperty(
      'expression',
      ['case input["mode"] do', '  "wait" -> 1', '  "fail" -> 2', '  _ -> 0', 'end'].join(
        '\n',
      ),
    );
    await editor.setTextProperty('branch_labels', 'edited success\nedited wait\nedited fail');

    await editor.selectCanvasNode('debug');
    await editor.setTextProperty('name', 'Edited Debug');
    await editor.setCodeProperty(
      'expression',
      '%{edited: true, greeting: state["greeting"]}',
    );
    await editor.setSelectProperty('log_level', 'warning');
    await editor.setTextProperty('state_key', 'edited_debug');

    await editor.selectCanvasNode('http_request');
    await editor.setTextProperty('name', 'Edited HTTP');
    await editor.setSelectProperty('method', 'POST');
    await editor.setCodeProperty('body_template', '{}');
    await editor.setSelectProperty('method', 'GET');
    await editor.setTextProperty('url', 'http://127.0.0.1:4003/health/startup');
    await editor.selectPropertiesTab('Auth');
    await editor.setSelectProperty('auth_type', 'bearer');
    await editor.setTextProperty('auth_token', 'edited-token');
    await editor.selectPropertiesTab('Advanced');
    await editor.setTextProperty('timeout_ms', '8000');
    await editor.setTextProperty('max_retries', '2');
    await editor.setTextProperty('expected_status', '200, 204');

    await editor.selectCanvasNode('delay');
    await editor.setTextProperty('name', 'Edited Delay');
    await editor.setTextProperty('duration_ms', '5');
    await editor.setTextProperty('max_duration_ms', '500');
    await editor.setTextProperty('description', 'Edited delay description');

    await editor.selectCanvasNode('for_each');
    await editor.setTextProperty('name', 'Edited Loop');
    await editor.setCodeProperty('source_expression', 'Map.get(state, "items", [])');
    await editor.setTextProperty('item_variable', 'item');
    await editor.setTextProperty('accumulator', 'edited_items');
    await editor.setTextProperty('batch_size', '3');
    await editor.setTextProperty('timeout_ms', '9000');
    await editor.selectPropertiesTab('Code');
    await editor.setCodeProperty('body_code', 'String.downcase(item)');

    await editor.selectCanvasNode('sub_flow');
    await editor.setTextProperty('name', 'Edited Sub Flow');
    await editor.setSelectProperty('flow_id', notification.id);
    await editor.setTextProperty('timeout_ms', '12000');
    await editor.setCodeProperty('mapping-message', 'state["greeting"]');
    await editor.setCodeProperty('mapping-channel', '"sms"');

    await editor.selectCanvasNode('webhook_wait');
    await editor.setTextProperty('name', 'Edited Webhook Wait');
    await editor.setTextProperty('event_type', 'edited_approval');
    await editor.setTextProperty('timeout_ms', '7200000');

    await editor.selectCanvasNode('fail');
    await editor.setTextProperty('name', 'Edited Fail');
    await editor.setTextProperty('description', 'Edited fail description');
    await editor.setCodeProperty('message', '"Edited failure for #{input["name"]}"');
    await editor.setSelectProperty('include_state', 'true');

    await editor.selectCanvasNode('ai');
    await editor.setTextProperty('name', 'Edited AI');
    await editor.setTextProperty('instructions', 'Greet {{input.name}}');
    await editor.selectPropertiesTab('Tools');
    const tool = editor.propertiesDrawer.locator(
      `[data-role="permission"][data-id="${notification.id}"]`,
    );
    await tool.getByRole('checkbox').click();
    await tool.getByRole('switch').click();
    await expect(tool.getByRole('switch')).toHaveAttribute('aria-checked', 'true');
    await editor.selectPropertiesTab('Advanced');
    await editor.setTextProperty('state_key', 'greeting_ai');
    await editor.setTextProperty('max_turns', '4');

    await editor.selectCanvasNode('approval');
    await editor.setTextProperty('name', 'Edited Approval');
    await editor.setTextProperty('title', 'Greet {{input.name}}?');
    await editor.setTextProperty('message', 'It is a new customer');
    await editor.setTextProperty('expires_in_hours', '24');

    await editor.selectCanvasNode('table');
    await editor.setTextProperty('name', 'Edited Table');
    await expect(editor.propertiesDrawer).toContainText('This project has no tables yet');
    await editor.selectPropertiesTab('Advanced');
    await editor.setTextProperty('state_key', 'greeted');

    await editor.selectCanvasNode('end', 'End (Answered)');
    await editor.setTextProperty('name', 'Edited End');
    await editor.setSelectProperty('output_mode', 'accumulate');

    await editor.saveDefinition();
    await editor.openJsonPreview();
    const definition = JSON.parse(await editor.jsonPreviewValue());
    await editor.closeJsonPreview();

    expect(node(definition, 'start').data).toMatchObject({
      name: 'Edited Start',
      timeout_ms: 45000,
    });
    expect(node(definition, 'elixir_code').data).toMatchObject({
      name: 'Edited Code',
      timeout_ms: 7000,
      undo_code: ':ok',
    });
    expect(node(definition, 'condition').data.branch_labels).toEqual({
      '0': 'edited success',
      '1': 'edited wait',
      '2': 'edited fail',
    });
    expect(node(definition, 'debug').data).toMatchObject({
      name: 'Edited Debug',
      log_level: 'warning',
      state_key: 'edited_debug',
    });
    expect(node(definition, 'http_request').data).toMatchObject({
      name: 'Edited HTTP',
      timeout_ms: 8000,
      max_retries: 2,
      expected_status: [200, 204],
      auth_config: { token: 'edited-token' },
    });
    expect(node(definition, 'delay').data).toMatchObject({
      name: 'Edited Delay',
      duration_ms: 5,
      max_duration_ms: 500,
    });
    expect(node(definition, 'for_each').data).toMatchObject({
      name: 'Edited Loop',
      accumulator: 'edited_items',
      batch_size: 3,
      timeout_ms: 9000,
      body_code: 'String.downcase(item)',
    });
    expect(node(definition, 'sub_flow').data).toMatchObject({
      name: 'Edited Sub Flow',
      flow_id: notification.id,
      timeout_ms: 12000,
      input_mapping: { message: 'state["greeting"]', channel: '"sms"' },
    });
    expect(node(definition, 'webhook_wait').data).toMatchObject({
      name: 'Edited Webhook Wait',
      event_type: 'edited_approval',
      timeout_ms: 7200000,
    });
    expect(node(definition, 'ai').data).toMatchObject({
      name: 'Edited AI',
      instructions: 'Greet {{input.name}}',
      tools: [{ type: 'flow', id: notification.id, approval: true }],
      state_key: 'greeting_ai',
      max_turns: 4,
    });
    expect(node(definition, 'approval').data).toMatchObject({
      name: 'Edited Approval',
      title: 'Greet {{input.name}}?',
      message: 'It is a new customer',
      expires_in_hours: 24,
    });
    expect(node(definition, 'table').data).toMatchObject({
      name: 'Edited Table',
      state_key: 'greeted',
    });
    expect(node(definition, 'fail').data).toMatchObject({
      name: 'Edited Fail',
      include_state: true,
    });
    expect(
      definition.nodes.find(
        (candidate: { type: string; data: Record<string, unknown> }) =>
          candidate.type === 'end' && candidate.data.name === 'Edited End',
      ),
    ).toBeTruthy();
  });
});

function node(definition: {
  nodes: Array<{ type: string; data: Record<string, unknown> }>;
}, type: string) {
  const found = definition.nodes.find((candidate) => candidate.type === type);
  if (!found) throw new Error(`Expected node type ${type}.`);
  return found;
}
