import { expect, test } from '@playwright/test';
import { shot } from '../../helpers/shots';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:flows Flows', () => {
  test('many steps come to one, which runs once with the result of each', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new FlowEditorPage(page);
    await editor.createTemplateFlow(
      workspace,
      'Quote an Order',
      'Quote for the shop',
      undefined,
      'Business Operations',
    );
    const entries = editor.propertiesDrawer.locator(
      '[data-role="step-entries"]',
    );

    await test.step('the panel says what the step receives', async () => {
      await editor.selectCanvasNode('elixir_code', 'Add Everything');
      await expect(entries).toContainText('3 steps come here');
      await expect(entries).toContainText('{{input.n3}}');
      await shot(page, 'join-many');
      await editor.selectCanvasNode('end');
      await expect(entries).toContainText('only one of them');
      await shot(page, 'join-one');
    });

    await test.step('one more connection, before it is saved', async () => {
      await editor.propertiesDrawer.getByTitle('Close').click();
      await editor.addNodeFromPalette('debug', { x: 180, y: 480 });
      await editor.connectNodes('start', 'debug');
      await editor.connectNodes(
        'debug',
        'elixir_code',
        undefined,
        'Add Everything',
      );
      await editor.selectCanvasNode('elixir_code', 'Add Everything');
      await expect(entries).toContainText('4 steps come here');
      await editor.saveDefinition();
    });

    await test.step('runs once, and the history shows each way', async () => {
      await editor.runFromDrawer({
        product: 'sofa',
        quantity: 3,
        distance_km: 20,
        customer: 'regular',
      });
      await editor.expectExecutionStatus('Completed');
      await expect(editor.executionsDrawer).toContainText(
        'We order it from the factory',
      );
      await expect(
        editor.executionsDrawer
          .getByTestId('flow-execution-node-row')
          .filter({ hasText: 'Add Everything' }),
      ).toHaveCount(1);
      await shot(page, 'join-history');
    });
  });
});
