import { test, expect } from '@playwright/test';
import { AiRequest, connectAiServer, startAiServer } from '../../helpers/aiServer';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

const BROKEN = 'raise "no mailbox for " <> input["email"]';
const FIXED = '{%{"to" => input["email"]}, state}';

// Answers as a model does: the whole flow, with only the wrong step changed
function fixFlow(request: AiRequest) {
  const messages = request.body.messages as { role: string; content: unknown }[];
  const prompt = JSON.stringify(messages.at(-1)?.content);
  const text = typeof messages.at(-1)?.content === 'string'
    ? (messages.at(-1)?.content as string)
    : (JSON.parse(prompt) as { text: string }[]).map((part) => part.text).join('');
  const definition = JSON.parse(text.split('~~~json\n')[1].split('\n~~~')[0]);
  const step = definition.nodes.find(
    (node: { data: { name: string } }) => node.data.name === 'Format Email Message',
  );
  step.data.code = FIXED;
  return `~~~json\n${JSON.stringify(definition)}\n~~~\nSummary: The step refused every address. Now it builds the message.`;
}

test.describe('@feature:flow-repair Flow repair', () => {
  test.setTimeout(120_000);

  test('finds the error, tests a step, compares versions and fixes the flow with AI', async ({
    page,
  }) => {
    const shot = async (name: string) => {
      if (process.env.SHOTS) await page.screenshot({ path: `${process.env.SHOTS}/${name}.png` });
    };
    await page.setViewportSize({ width: 1600, height: 1000 });
    const server = await startAiServer(fixFlow);

    try {
      const workspace = seedWorkspace();
      await new LoginPage(page).loginWithPassword(workspace.email, workspace.password);
      const { form, row } = await connectAiServer(page, workspace, server.url);
      await form.getByRole('button', { name: 'Save' }).click();
      await expect(row).toContainText('My server');

      const editor = new FlowEditorPage(page);
      const flow = await editor.createTemplateFlow(workspace, 'Hello World', 'Greeter');
      await editor.selectCanvasNode('elixir_code', 'Format Email Message');
      await editor.setCodeProperty('code', BROKEN);
      await editor.saveDefinition();

      // It fails, and the screen shows why
      await editor.runFromDrawer({ name: 'Ana', email: 'ana@example.com' });
      const history = editor.executionsDrawer;
      await expect(page.getByTestId('flow-execution-error')).toContainText('no mailbox for');
      await expect(history.locator('[data-role="execution-version"]')).toContainText('Version 2');
      await page.waitForTimeout(400);
      await shot('1-failed');

      // Test the step alone, with what it received. Its picture opens it in the history
      await page.locator('#node-5').click();
      await history.locator('[data-role="test-step"]').click();
      const stepTest = page.getByTestId('flow-step-test-drawer');
      await expect(stepTest).toContainText('ana@example.com');
      await expect(editor.propertiesDrawer).toHaveAttribute('data-node-id', '5');
      await stepTest.getByTestId('flow-step-test-run').click();
      await expect(stepTest.locator('[data-role="step-test-result"]')).toHaveAttribute(
        'data-status',
        'failed',
      );
      await shot('2-step-fails');
      await editor.setCodeProperty('code', '{input["email"], state}');
      await stepTest.getByTestId('flow-step-test-run').click();
      await expect(stepTest.locator('[data-role="step-test-result"]')).toHaveAttribute(
        'data-status',
        'completed',
      );
      await shot('3-step-works');
      await editor.setCodeProperty('code', BROKEN);
      await editor.saveDefinition();

      // Ask the AI. The canvas goes back to the flow and shows the proposal
      await editor.openHistory();
      await editor.selectFirstExecution();
      await page.getByTestId('flow-fix-with-ai').click();
      const review = page.getByTestId('flow-review-drawer');
      await expect(review.locator('[data-verdict="works"]')).toBeVisible({ timeout: 30_000 });
      await expect(review.locator('[data-role="proposal-explanation"]')).toContainText('refused');
      await expect(review.locator('[data-role="changed-step"]')).toHaveCount(1);
      await expect(page.locator('#node-5')).toHaveAttribute('data-change', 'changed');
      await page.waitForTimeout(400);
      await shot('4-review');
      const prompt = JSON.stringify(server.requests.at(-1)?.body);
      expect(prompt).toContain('no mailbox for');

      // Accept, and continue the execution from where it failed
      await page.getByRole('button', { name: 'Accept' }).click();
      await expect(page).toHaveURL(/\?execution=/);
      await editor.dismissFlashes();
      await page.getByTestId('flow-run-again').click();
      const plan = page.getByTestId('flow-rerun-plan');
      await expect(plan.locator('[data-state="saved"]')).toHaveCount(4);
      // The condition keeps its branch, so the other ones do not run
      await expect(plan.locator('[data-state="runs"]')).toHaveCount(2);
      await shot('5-run-again');
      await page.getByTestId('flow-rerun-confirm').click();
      await expect(history.locator('[data-role="execution-source"]')).toBeVisible();
      await editor.expectExecutionStatus('Completed');
      await expect(history.locator('[data-role="reused"]')).toHaveCount(4);
      await page.waitForTimeout(400);
      await shot('6-worked');

      // The history of the flow, and back to the first version
      await page.goto(editor.flowEditPath(workspace, flow.id));
      await page.getByTestId('flow-action-versions').click();
      const versions = page.getByTestId('flow-versions-drawer');
      await expect(versions.locator('[data-role="version"]').first()).toHaveAttribute(
        'data-origin',
        'ai',
      );
      await page.waitForTimeout(400);
      await shot('7-versions');
      await versions.locator('[data-role="version"][data-number="2"]').click();
      await expect(versions.locator('[data-role="changed-step"]')).toHaveCount(1);
      await shot('8-comparison');
      await versions.locator('[data-role="version-comparison"]').waitFor();
      await versions.getByTitle('Back').click();
      await versions.locator('[data-role="version"][data-number="1"]').click();
      await versions.getByTestId('flow-version-restore').click();
      await expect(versions.locator('[data-role="version"]').first()).toHaveAttribute(
        'data-origin',
        'restored',
      );
      await editor.dismissFlashes();
      await editor.openJsonPreview();
      expect(await editor.jsonPreviewValue()).not.toContain('no mailbox for');
    } finally {
      server.close();
    }
  });
});
