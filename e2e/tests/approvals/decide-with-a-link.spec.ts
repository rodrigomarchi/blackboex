import { test, expect } from '@playwright/test';
import { shot } from '../../helpers/shots';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:approvals Approvals with a link', () => {
  test.setTimeout(90_000);

  test('a customer without an account decides, and the flow continues', async ({
    page,
    browser,
  }) => {
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(workspace.email, workspace.password);

    const editor = new FlowEditorPage(page);
    const flow = await editor.createTemplateFlow(
      workspace,
      'Quote for a Customer',
      'Quotes',
      workspace.project,
      'Business Operations',
    );
    await editor.expectCanvasNodeTypes(['approval']);

    // The step says which flow sends the link
    await page.locator('.drawflow-node').filter({ hasText: 'Ask the Customer' }).click();
    const choice = page.getByTestId('flow-prop-link_flow_id');
    await expect(choice.locator('option:checked')).toContainText('Send Approval Link');
    await choice.scrollIntoViewIfNeeded();
    await shot(page, 'approval-step');
    await page.getByTitle('Close').click();
    await editor.activateFlow();

    const response = await editor.callWebhook(flow.webhook, {
      customer: 'Rita',
      email: 'rita@example.com',
      service: 'New website',
      total: 2400,
    });
    const run = await response.json();
    expect(run.status).toBe('halted');

    const base = `/orgs/${workspace.org.slug}/projects/${workspace.project.slug}`;
    await page.goto(`${base}/approvals`);
    const url = await page
      .locator('[data-role="approval-link"] [data-role="url"]')
      .innerText();
    await shot(page, 'approval-with-link');

    const customer = await (await browser.newContext()).newPage();
    await customer.goto(url);
    await expect(customer.locator('.phx-connected').first()).toBeAttached();
    await expect(customer.getByText('Quote: New website')).toBeVisible();
    await shot(customer, 'public-approval');
    await customer.setViewportSize({ width: 390, height: 844 });
    await shot(customer, 'public-approval-phone');

    // Enter in the name does not decide
    await customer.getByLabel('Your name').fill('Rita Gomes');
    await customer.getByLabel('Your name').press('Enter');
    await expect(customer.getByRole('button', { name: 'Approve' })).toBeVisible();
    await customer.getByLabel('Note').fill('Please start on Monday');
    await customer.getByRole('button', { name: 'Approve' }).click();
    await expect(customer.locator('[data-role="decided"]')).toContainText('By Rita Gomes');
    await shot(customer, 'public-approval-decided');

    // The page of the team changes by itself, and the link takes no other decision
    await expect(page.locator('[data-role="closed-approval"]')).toContainText('Rita Gomes');
    await shot(page, 'approval-decided-with-link');
    await customer.reload();
    await expect(customer.locator('[data-role="decided"]')).toBeVisible();

    await expect
      .poll(
        async () => (await (await page.request.get(run.status_url)).json()).data.output,
        { timeout: 15_000 },
      )
      .toContain('Rita Gomes accepted New website');
  });
});
