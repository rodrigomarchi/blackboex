import { expect, Page, test } from '@playwright/test';
import { AiRequest, connectAiServer, startAiServer } from '../../helpers/aiServer';
import { shot } from '../../helpers/shots';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

const SCORE = `score = if is_integer(input["budget"]) and input["budget"] >= 1000, do: 100, else: 50
{%{"score" => score, "qualified" => true, "lead" => input}, Map.put(state, "score", score)}`;

// The same model writes the reply and checks it
function answer({ body }: AiRequest) {
  const [tool] = body.tools as { function: { parameters: { properties: object } } }[];
  if ('verdicts' in tool.function.parameters.properties)
    return {
      verdicts: [
        { passed: true, reason: 'It says sorry for the wait.' },
        { passed: false, reason: 'It says that the order arrives on Friday.' },
      ],
    };
  return { subject: 'problem', urgent: true, text: 'I am so sorry, Rita! It arrives on Friday.' };
}

const row = (page: Page, name: string) =>
  page.locator(`[data-role="quality-case"][data-name="${name}"]`);

test.describe('@feature:quality Tests of the answers of a flow', () => {
  test.setTimeout(120_000);

  test('finds a wrong answer, and shows that a change made it better', async ({ page }) => {
    await page.setViewportSize({ width: 1440, height: 1000 });
    const workspace = seedWorkspace({ samples: true });
    await new LoginPage(page).loginWithPassword(workspace.email, workspace.password);
    const editor = new FlowEditorPage(page);
    const score = page.locator('[data-role="quality-score"]');

    await test.step('the example has a case that is not good', async () => {
      await editor.openFlowsIndex(workspace);
      await page.getByPlaceholder('Search flows').fill('Lead Scoring');
      await page.getByRole('link', { name: 'Lead Scoring' }).first().click();
      await editor.waitForEditor();
      await page.getByTestId('flow-action-quality').click();
      await expect(score).toContainText('2/3', { timeout: 30_000 });
      await row(page, 'Budget of exactly 1000').getByRole('link').first().click();
      await expect(page.locator('[data-role="case-detail"]')).toContainText('It answered');
      await shot(page, 'quality-not-good');
    });

    await test.step('the flow changes, and the case gets better', async () => {
      await page.getByTitle('Back to the flow').click();
      await editor.waitForEditor();
      await editor.selectCanvasNode('elixir_code', 'Score Lead');
      await editor.setCodeProperty('code', SCORE);
      await editor.saveDefinition();
      await page.getByTestId('flow-action-quality').click();
      await page.getByTestId('quality-run').click();
      await expect(score).toContainText('3/3', { timeout: 30_000 });
      await expect(
        row(page, 'Budget of exactly 1000').locator('[data-change="better"]'),
      ).toBeVisible();
      await shot(page, 'quality-better');
    });

    await test.step('a run of the history becomes a case', async () => {
      await page.getByTitle('Back to the flow').click();
      await editor.waitForEditor();
      await editor.runFromDrawer({ name: 'Bia', company: 'Bia Ltd', budget: 9000 });
      await page.getByTestId('flow-make-test').click();
      await expect(page.locator('[data-role="from-execution"]')).toContainText('qualified');
      await expect(page.locator('#json-input')).toContainText('Bia Ltd');
      await page.getByLabel('Name', { exact: true }).fill('Without an email');
      await page.getByRole('button', { name: 'Has a number' }).click();
      await page.getByLabel('Field of the answer').fill('score');
      await page.getByLabel('Value').fill('80');
      await page.getByRole('button', { name: 'Goes through a step' }).click();
      await page.getByLabel('Step', { exact: true }).selectOption({ label: 'Enrich Lead' });
      await shot(page, 'quality-from-history');
      await page.getByTestId('case-save').click();
      await expect(page.locator('[data-role="case-detail"]')).toContainText('Enrich Lead');
      await page.getByTestId('quality-run').click();
      await expect(score).toContainText('4/4', { timeout: 30_000 });
      await expect(
        row(page, 'Without an email').locator('[data-change="new"]'),
      ).toBeVisible();
    });
  });

  test('an AI checks what a rule cannot, and nobody has to approve', async ({ page }) => {
    await page.setViewportSize({ width: 1440, height: 1100 });
    const server = await startAiServer(answer);

    try {
      const workspace = seedWorkspace();
      await new LoginPage(page).loginWithPassword(workspace.email, workspace.password);
      const { form, row: integration } = await connectAiServer(page, workspace, server.url);
      await form.getByRole('button', { name: 'Save' }).click();
      await expect(integration).toContainText('My server');

      const editor = new FlowEditorPage(page);
      await editor.createTemplateFlow(
        workspace,
        'Support Assistant',
        'Support',
        undefined,
        'AI & LLM',
      );
      await page.getByTestId('flow-action-quality').click();
      await expect(page.getByText('Know if a change made the answers better')).toBeVisible();
      await shot(page, 'quality-empty');
      await page.getByTestId('quality-first-case').click();

      await page.getByLabel('Name', { exact: true }).fill('Late order');
      const kind = page.getByRole('button', { name: 'An AI confirms' });
      const wishes = page.getByLabel('What the AI must confirm');
      await kind.click();
      await wishes.first().fill('It says sorry');
      await kind.click();
      await wishes.nth(1).fill('It does not promise a date');
      await page.getByRole('button', { name: 'Has a text' }).click();
      await page.getByLabel('Field of the answer').nth(2).fill('reply.subject');
      await page.getByLabel('Value').fill('problem');

      const outside = page.locator('[data-role="outside"]');
      await expect(outside).toHaveCount(1);
      await outside.getByRole('button', { name: 'Write its answer' }).click();
      await expect(outside.getByRole('radio', { name: 'Approved' })).toBeChecked();
      await expect(wishes.nth(1)).toHaveValue('It does not promise a date');
      await shot(page, 'quality-new-case');
      await page.screenshot({ path: test.info().outputPath('case.png'), fullPage: true });
      await page.getByTestId('case-save').click();

      await page.getByTestId('quality-run').click();
      const detail = page.locator('[data-role="case-detail"]');
      await expect(page.locator('[data-role="quality-score"]')).toContainText('0/1');
      await expect(row(page, 'Late order').locator('[data-status="failed"]')).toBeVisible({
        timeout: 30_000,
      });
      await row(page, 'Late order').getByRole('link').first().click();
      await expect(detail).toContainText('It says that the order arrives on Friday.');
      await expect(detail.locator('[data-role="check"][data-passed="true"]')).toHaveCount(2);
      await shot(page, 'quality-ai-verdict');

      await page.getByRole('link', { name: 'See each step' }).click();
      await expect(page.locator('[data-role="execution-case"]')).toBeVisible();
      await expect(page.getByTestId('flow-run-again')).toHaveCount(0);
      await shot(page, 'quality-execution');
      await page.goto(`/orgs/${workspace.org.slug}/projects/${workspace.project.slug}/approvals`);
      await expect(page.getByText('Send this reply to')).toHaveCount(0);
    } finally {
      server.close();
    }
  });
});
