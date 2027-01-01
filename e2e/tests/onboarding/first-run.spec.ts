import { test, expect } from '@playwright/test';
import { SetupPage } from '../../pages/SetupPage';

test.describe('@feature:onboarding First-run onboarding', () => {
  test('creates the platform admin, organization, and initial project', async ({
    page,
  }) => {
    const setup = new SetupPage(page);
    const runId = Date.now();
    const adminEmail = `admin-${runId}@example.com`;
    const password = 'test-password-123';
    const organizationName = `E2E Org ${runId}`;

    await setup.openThroughFirstRunRedirect();
    await setup.createAccount(adminEmail, password, organizationName);

    await expect(page).toHaveURL(/\/orgs\/[^/]+\/projects\/[^/]+$/);
    await expect(
      page.locator('#app-sidebar-desktop [data-area="overview"][aria-current="page"]'),
    ).toBeVisible();

    const setupResponse = await page.request.get('/setup');
    expect(setupResponse.status()).toBe(404);
  });
});
