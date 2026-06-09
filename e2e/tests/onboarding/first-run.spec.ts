import { test, expect } from '@playwright/test';
import { SetupPage } from '../../pages/SetupPage';

test.describe('@feature:onboarding First-run onboarding', () => {
  test('creates the platform admin, organization, and initial project', async ({
    page,
  }) => {
    const setup = new SetupPage(page);
    const runId = Date.now();
    const appName = 'Blackboex E2E';
    const publicUrl = 'http://localhost:4003';
    const adminEmail = `admin-${runId}@example.com`;
    const password = 'test-password-123';
    const organizationName = `E2E Org ${runId}`;

    await setup.openThroughFirstRunRedirect();
    await setup.fillInstance(appName, publicUrl);
    await setup.fillAdmin(adminEmail, password);
    await setup.fillOrganization(organizationName);

    await expect(page.getByText(appName)).toBeVisible();
    await expect(page.getByText(publicUrl)).toBeVisible();
    await expect(page.getByText(adminEmail)).toBeVisible();
    await expect(page.getByText(`${organizationName} / Examples`)).toBeVisible();

    await setup.complete();

    await expect(page).toHaveURL(/\/orgs\/[^/]+\/projects\/[^/]+$/);
    await expect(
      page.getByRole('heading', { name: 'Project Settings' }),
    ).toBeVisible();

    const setupResponse = await page.request.get('/setup');
    expect(setupResponse.status()).toBe(404);
  });
});
