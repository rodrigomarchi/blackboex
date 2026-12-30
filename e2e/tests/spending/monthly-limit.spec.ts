import { expect, test } from '@playwright/test';
import { connectAiServer, startAiServer } from '../../helpers/aiServer';
import { shot } from '../../helpers/shots';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:spending AI spending', () => {
  test.setTimeout(120_000);

  test('warns close to the limit, stops the AI at it, and starts again', async ({
    page,
  }) => {
    await page.setViewportSize({ width: 1440, height: 1000 });
    const server = await startAiServer(() => 'Hello Ana');

    try {
      const workspace = seedWorkspace();
      await new LoginPage(page).loginWithPassword(
        workspace.email,
        workspace.password,
      );
      const spending = `/orgs/${workspace.org.slug}/projects/${workspace.project.slug}/settings/spending`;
      const limit = page.locator('[data-role="spending-limit"]');
      const banner = page.locator('[data-role="spending-banner"]');
      const editor = new FlowEditorPage(page);
      const input = { name: 'Ana' };

      const setLimit = async (button: string, dollars: string) => {
        await page.goto(spending);
        await page.locator(`[data-role="${button}"]`).first().click();
        await page
          .getByLabel('US dollars in a month')
          .fill(dollars);
        await page.getByRole('button', { name: 'Save', exact: true }).click();
        await expect(page.locator('#limit-form')).toHaveCount(0);
      };

      await test.step('a model that costs 40 cents for each call', async () => {
        const { form, row } = await connectAiServer(page, workspace, server.url);
        await form.getByText('Model limits and prices').click();
        await form.getByLabel('Input price').fill('100000');
        await form.getByLabel('Output price').fill('100000');
        await form.getByRole('button', { name: 'Save' }).click();
        await expect(row).toContainText('My server');
      });

      await test.step('the project gets a limit', async () => {
        await page.goto(spending);
        await shot(page, 'spending-empty');
        await page.locator('[data-role="project-limit"]').click();
        await shot(page, 'spending-form');
        await setLimit('project-limit', '0.50');
        await expect(limit).toContainText('0%');
      });

      const flow = await editor.createBlankFlow(workspace, 'Greeter');

      await test.step('the first call leaves the project close to it', async () => {
        await editor.addNodeFromPalette('start', { x: 60, y: 200 });
        await editor.addNodeFromPalette('ai', { x: 330, y: 200 });
        await editor.addNodeFromPalette('end', { x: 620, y: 200 });
        await editor.connectNodes('start', 'ai');
        await editor.connectNodes('ai', 'end');
        await editor.selectCanvasNode('ai');
        await editor.setTextProperty('instructions', 'Say hello');
        await editor.saveDefinition();
        await editor.runFromDrawer(input);
        await editor.expectExecutionStatus('Completed');
        await editor.openFlow(workspace, flow);
        await expect(banner).toHaveAttribute('data-level', 'near');
        await shot(page, 'spending-near');
      });

      await test.step('the second one passes it, and the third does not start', async () => {
        await editor.runFromDrawer(input);
        await editor.expectExecutionStatus('Completed');
        await editor.openFlow(workspace, flow);
        await expect(banner).toContainText('AI stopped in this project');
        const calls = server.requests.length;
        await editor.runFromDrawer(input);
        await expect(page.getByTestId('flow-execution-error')).toContainText(
          'This project reached its limit of AI spending for the month ($0.50)',
        );
        expect(server.requests).toHaveLength(calls);
        await shot(page, 'spending-stopped');
      });

      await test.step('the page says where the money went', async () => {
        await page.goto(spending);
        await expect(page.locator('[data-role="spending-total"]')).toContainText('$0.80');
        await expect(limit).toHaveAttribute('data-level', 'reached');
        await expect(page.locator('#spending-flows')).toContainText('Greeter');
        await expect(page.locator('#spending-models')).toContainText('local-model');
        await page.locator('[data-role="bar"]').last().hover();
        await shot(page, 'spending-reached');
      });

      await test.step('a higher limit starts it again, and the flow has its own', async () => {
        await setLimit('project-limit', '100');
        await setLimit('flow-limit', '0.60');
        await expect(page.locator('#spending-flows')).toContainText('stopped at its limit');
        await shot(page, 'spending-flow-limit');
        await editor.openFlow(workspace, flow);
        await expect(banner).toContainText('AI stopped in this flow');
        await setLimit('flow-limit', '5');
        await editor.openFlow(workspace, flow);
        await expect(banner).toHaveCount(0);
        await editor.runFromDrawer(input);
        await editor.expectExecutionStatus('Completed');
      });
    } finally {
      server.close();
    }
  });
});
