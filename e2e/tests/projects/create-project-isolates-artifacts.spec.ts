import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';
import { PageEditorPage } from '../../pages/PageEditorPage';
import { PlaygroundEditorPage } from '../../pages/PlaygroundEditorPage';
import { ProjectPage } from '../../pages/ProjectPage';

test.describe('@feature:projects Projects', () => {
  test('creates a project and keeps existing pages, playgrounds, and flows scoped to the original project', async ({
    page,
  }) => {
    const workspace = seedWorkspace();

    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const projects = new ProjectPage(page);
    await projects.openProjectsIndex(workspace);
    await expect(
      page.getByRole('heading', { name: 'Projects', exact: true }),
    ).toBeVisible();
    await expect(
      page
        .locator('[data-role="thing-card"]')
        .filter({ hasText: workspace.project.name }),
    ).toHaveCount(1);

    const pageEditor = new PageEditorPage(page);
    await pageEditor.createBlankPage(workspace);
    await pageEditor.renameTitle('Alpha Project Page');
    await pageEditor.replaceContent('alpha project page content should not leak');

    const playgroundEditor = new PlaygroundEditorPage(page);
    await playgroundEditor.createBlankPlayground(workspace);
    await playgroundEditor.replaceCode(
      'IO.puts("alpha playground code should not leak")',
    );
    await playgroundEditor.saveCode();

    const flowEditor = new FlowEditorPage(page);
    await flowEditor.createBlankFlow(workspace, 'Alpha Flow');

    const beta = await projects.createProject(
      workspace,
      `Beta Project ${Date.now()}`,
    );
    await expect(page.locator('#app-sidebar-desktop-tree')).toContainText(beta.name);

    await pageEditor.createBlankPage(workspace, beta);
    await expect(pageEditor.titleInput).not.toHaveValue('Alpha Project Page');
    await expect(pageEditor.editor).not.toContainText(
      'alpha project page content should not leak',
    );

    await playgroundEditor.createBlankPlayground(workspace, beta);
    await expect(playgroundEditor.codeContent).not.toContainText(
      'alpha playground code should not leak',
    );

    await flowEditor.openFlowsIndex(workspace, beta);
    await expect(page.getByText('Alpha Flow', { exact: true })).not.toBeVisible();

    await page.goto(projects.projectSettingsPath(workspace, workspace.project));
    await expect(page.getByLabel('Project Name')).toHaveValue(
      workspace.project.name,
    );

    await page.goto('/');
    await expect(page).toHaveURL(
      new RegExp(`/orgs/${workspace.org.slug}/projects/${workspace.project.slug}$`),
    );
  });
});
