import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:flows Flows', () => {
  test('creates a blank flow from scratch, wires nodes, saves, activates, and runs it', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new FlowEditorPage(page);
    await editor.createBlankFlow(workspace, 'Scratch Flow');

    await editor.addNodeFromPalette('start', { x: 160, y: 180 });
    await editor.addNodeFromPalette('elixir_code', { x: 420, y: 180 });
    await editor.addNodeFromPalette('end', { x: 680, y: 180 });

    await editor.connectNodes('start', 'elixir_code');
    await editor.connectNodes('elixir_code', 'end');

    await editor.selectCanvasNode('start');
    await editor.setTextProperty('name', 'Scratch Start');

    await editor.selectCanvasNode('elixir_code');
    await editor.setTextProperty('name', 'Build Scratch Output');
    await editor.setCodeProperty(
      'code',
      [
        'message = "Built from scratch: #{input["name"]}"',
        '{%{"message" => message}, Map.put(state, "message", message)}',
      ].join('\n'),
    );

    await editor.selectCanvasNode('end');
    await editor.setTextProperty('name', 'Scratch End');

    await editor.saveDefinition();
    await page.getByTestId('flow-action-activate').click();
    await expect(page.getByText('Flow activated. Webhook is now live.')).toBeVisible();

    await editor.runFromDrawer({ name: 'Rodrigo' });
    await editor.expectExecutionStatus('completed');
    await expect(editor.executionsDrawer).toContainText(
      'Built from scratch: Rodrigo',
    );
    await editor.expectTimelineNodes([
      'Scratch Start',
      'Build Scratch Output',
      'Scratch End',
    ]);
  });
});
