import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { EnvVarsPage } from '../../pages/EnvVarsPage';
import { LoginPage } from '../../pages/LoginPage';
import { ProjectPage } from '../../pages/ProjectPage';

test.describe('@feature:env-vars Project Env Vars', () => {
  test('keeps env vars masked, validates duplicate names, and isolates values by project', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const envVars = new EnvVarsPage(page);
    await envVars.open(workspace);
    await expect(page.getByText('No env vars yet')).toBeVisible();
    await envVars.create('E2E_ISOLATED_SECRET', 'alpha-secret-value');

    await page.reload();
    await envVars.expectMasked('E2E_ISOLATED_SECRET', 'alpha-secret-value');

    await page.getByRole('button', { name: 'New Env Var' }).click();
    const createForm = page.locator('#create-env-var-form');
    await createForm.getByLabel('Name').fill('E2E_ISOLATED_SECRET');
    await createForm.getByLabel('Value').fill('duplicate-secret-value');
    await createForm.getByRole('button', { name: 'Create' }).click();
    await expect(page.getByText('Please fix the errors below.')).toBeVisible();
    await expect(createForm).toContainText('has already been taken');
    await expect(envVars.row('E2E_ISOLATED_SECRET')).toHaveCount(1);
    await createForm.getByRole('button', { name: 'Cancel' }).click();

    const betaProject = await new ProjectPage(page).createProject(
      workspace,
      `Env Isolated Project ${Date.now()}`,
    );

    await envVars.open(workspace, betaProject);
    await expect(envVars.row('E2E_ISOLATED_SECRET')).toHaveCount(0);
    await envVars.create('E2E_ISOLATED_SECRET', 'beta-secret-value');
    await envVars.expectMasked('E2E_ISOLATED_SECRET', 'beta-secret-value');

    await envVars.open(workspace);
    await envVars.expectMasked('E2E_ISOLATED_SECRET', 'alpha-secret-value');
  });
});
