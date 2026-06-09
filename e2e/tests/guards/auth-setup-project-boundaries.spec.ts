import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:guards Route guards and setup boundaries', () => {
  test('enforces auth, hides completed setup, keeps public routes public, and blocks wrong org/project access', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    const otherWorkspace = seedWorkspace();
    const protectedPath = `/orgs/${workspace.org.slug}/projects/${workspace.project.slug}/settings`;

    await page.goto(protectedPath);
    await expect(page).toHaveURL(/\/users\/log-in/);

    const setupResponse = await page.goto('/setup');
    expect(setupResponse?.status()).toBe(404);
    await expect(page).toHaveURL('/setup');

    const publicResponse = await page.goto('/p/not-real-org/not-real-api');
    expect(publicResponse?.status()).toBe(404);
    await expect(page).not.toHaveURL(/\/users\/log-in/);

    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const wrongOrgResponse = await page.goto(
      `/orgs/${otherWorkspace.org.slug}/projects/${otherWorkspace.project.slug}/settings`,
    );
    expect(wrongOrgResponse?.status()).toBe(404);
    await expect(page.getByText('Not Found', { exact: true })).toBeVisible();

    const wrongProjectResponse = await page.goto(
      `/orgs/${workspace.org.slug}/projects/not-a-real-project/settings`,
    );
    expect(wrongProjectResponse?.status()).toBe(404);
    await expect(page.getByText('Not Found', { exact: true })).toBeVisible();

    await page.goto(
      `/orgs/${workspace.org.slug}/projects/${workspace.project.slug}/flows/00000000-0000-0000-0000-000000000000/edit`,
    );
    await expect(page.getByText('Flow not found.')).toBeVisible();
    await expect(page).toHaveURL(
      new RegExp(`/orgs/${workspace.org.slug}/projects/${workspace.project.slug}/flows$`),
    );
  });
});
