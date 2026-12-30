import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:approvals Approvals', () => {
  test.setTimeout(90_000);

  test('a flow asks a person, who decides, and the flow continues', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new FlowEditorPage(page);
    const flow = await editor.createTemplateFlow(
      workspace,
      'Approval Workflow',
      'Purchases',
      workspace.project,
      'Advanced',
    );
    await editor.expectCanvasNodeTypes(['approval']);
    await editor.activateFlow();

    const run = async (request: string, amount: number) => {
      const response = await editor.callWebhook(flow.webhook, {
        request,
        amount,
        auto_approve_below: 100,
      });
      const body = await response.json();
      expect(body.status).toBe('halted');
      expect(body.resume_url).toBeUndefined();
      return body.status_url as string;
    };

    const laptop = await run('Laptop', 2400);

    const base = `/orgs/${workspace.org.slug}/projects/${workspace.project.slug}`;
    await page.goto(`${base}/flows`);
    const count = page.locator(
      '#app-sidebar-desktop [data-role="sidebar-count"]',
    );
    await expect(count).toHaveText('1');

    // The second one arrives while the page is open
    const chairs = await run('Chairs', 900);
    await expect(count).toHaveText('2');

    await page.locator('#app-sidebar-desktop').getByText('Approvals').click();
    await expect(page).toHaveURL(new RegExp(`${base}/approvals$`));

    const card = (title: string) =>
      page.locator('[data-role="approval"]').filter({ hasText: title });
    await expect(card('Laptop: 2400')).toContainText('Purchases');
    await card('Laptop: 2400')
      .getByPlaceholder('Add a note')
      .fill('Within the budget');
    await card('Laptop: 2400').getByRole('button', { name: 'Approve' }).click();
    await expect(card('Laptop: 2400')).toHaveCount(0);
    await card('Chairs: 900').getByRole('button', { name: 'Reject' }).click();

    await expect(page.getByText('Nothing waits for you')).toBeVisible();
    await expect(count).toHaveCount(0);
    await expect(page.locator('[data-role="closed-approval"]')).toHaveCount(2);

    const decision = async (url: string) => {
      const body = await (await page.request.get(url)).json();
      return body.data.output;
    };
    await expect
      .poll(() => decision(laptop), { timeout: 15_000 })
      .toMatchObject({
        decision: 'approved',
        reason: 'Within the budget',
        approved_by: workspace.email,
      });
    await expect
      .poll(() => decision(chairs), { timeout: 15_000 })
      .toMatchObject({ decision: 'rejected' });
  });
});
