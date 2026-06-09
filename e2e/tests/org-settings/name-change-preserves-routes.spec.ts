import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';
import { ProjectPage } from '../../pages/ProjectPage';

test.describe('@feature:org-settings Organization and project settings', () => {
  test('persists org and project display names without breaking their scoped routes', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const renamedOrg = `Renamed Org ${Date.now()}`;
    const orgSettingsPath = `/orgs/${workspace.org.slug}/settings/general`;
    await page.goto(orgSettingsPath);
    await expect(
      page.getByRole('heading', { name: 'Organization Settings' }),
    ).toBeVisible();
    await page.getByLabel('Organization Name').fill(renamedOrg);
    await page.getByRole('button', { name: 'Save Changes' }).click();
    await expect(page.getByText('Organization updated successfully')).toBeVisible();

    await page.reload();
    await expect(page).toHaveURL(new RegExp(`${workspace.org.slug}/settings/general$`));
    await expect(page.getByLabel('Organization Name')).toHaveValue(renamedOrg);
    await expect(page.locator('#app-sidebar-desktop')).toContainText(renamedOrg);

    const projects = new ProjectPage(page);
    const renamedProject = `Renamed Project ${Date.now()}`;
    const projectSettingsPath = projects.projectSettingsPath(
      workspace,
      workspace.project,
    );
    await page.goto(projectSettingsPath);
    await expect(
      page.getByRole('heading', { name: 'Project Settings' }),
    ).toBeVisible();
    await page.getByLabel('Project Name').fill(renamedProject);
    await page.getByRole('button', { name: 'Save Changes' }).click();
    await expect(page.getByText('Project updated successfully')).toBeVisible();

    await page.reload();
    await expect(page).toHaveURL(
      new RegExp(`${workspace.project.slug}/settings/general$`),
    );
    await expect(page.getByLabel('Project Name')).toHaveValue(renamedProject);
    await expect(page.locator('#app-sidebar-desktop')).toContainText(renamedProject);
  });
});
