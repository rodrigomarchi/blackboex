import { test, expect, Page } from '@playwright/test';
import { seedWorkspace, SeededWorkspace } from '../../helpers/workspace';
import { FlowEditorPage } from '../../pages/FlowEditorPage';
import { LoginPage } from '../../pages/LoginPage';
import { PageEditorPage } from '../../pages/PageEditorPage';
import { PlaygroundEditorPage } from '../../pages/PlaygroundEditorPage';
import { ProjectPage } from '../../pages/ProjectPage';

test.describe('@feature:navigation Dashboard and global navigation', () => {
  test('reaches UI-created artifacts and settings sections through sidebar navigation after reload', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const projectPage = new ProjectPage(page);
    const pageEditor = new PageEditorPage(page);
    const playgroundEditor = new PlaygroundEditorPage(page);
    const flowEditor = new FlowEditorPage(page);

    await page.goto(projectPage.projectSettingsPath(workspace, workspace.project));
    await createFromSidebar(page, workspace, 'Pages', 'Navigation Page');
    await pageEditor.waitForEditor();
    await pageEditor.replaceContent('navigation page body persists');
    const pageSlug = pageEditor.currentPageSlug();

    await page.goto(projectPage.projectSettingsPath(workspace, workspace.project));
    await createFromSidebar(page, workspace, 'Playgrounds', 'Navigation Playground');
    await playgroundEditor.waitForEditor();
    await playgroundEditor.replaceCode('IO.puts("navigation playground output")');
    await playgroundEditor.saveCode();
    const playgroundSlug = playgroundEditor.currentPlaygroundSlug();

    await page.goto(projectPage.projectSettingsPath(workspace, workspace.project));
    await createFromSidebar(page, workspace, 'Flows', 'Navigation Flow');
    await flowEditor.waitForEditor();
    const flowId = flowEditor.currentFlowId();

    await page.goto(projectPage.projectSettingsPath(workspace, workspace.project));
    await page.reload();
    await expect(
      page.getByRole('heading', { name: 'Project Settings' }),
    ).toBeVisible();
    await expect(
      desktopSidebar(page).getByRole('link', { name: 'Agent', exact: true }),
    ).toHaveCount(0);
    await expect(desktopSidebar(page).locator('a[href$="/agent"]')).toHaveCount(0);

    await openSidebarGroup(page, workspace, 'Pages');
    await page.getByRole('link', { name: 'Navigation Page' }).click();
    await expect(page).toHaveURL(
      new RegExp(`/pages/${pageSlug}/edit$`),
    );
    await expect(pageEditor.editor).toContainText('navigation page body persists');

    await page.goBack();
    await expect(
      page.getByRole('heading', { name: 'Project Settings' }),
    ).toBeVisible();
    await page.goForward();
    await expect(page).toHaveURL(new RegExp(`/pages/${pageSlug}/edit$`));
    await expect(pageEditor.editor).toContainText('navigation page body persists');

    await page.goto(projectPage.projectSettingsPath(workspace, workspace.project));
    await openSidebarGroup(page, workspace, 'Playgrounds');
    await page.getByRole('link', { name: 'Navigation Playground' }).click();
    await expect(page).toHaveURL(
      new RegExp(`/playgrounds/${playgroundSlug}/edit$`),
    );
    await expect(playgroundEditor.codeContent).toContainText(
      'navigation playground output',
    );

    await page.goto(projectPage.projectSettingsPath(workspace, workspace.project));
    await openSidebarGroup(page, workspace, 'Flows');
    await page.getByRole('link', { name: 'Navigation Flow' }).click();
    await expect(page).toHaveURL(new RegExp(`/flows/${flowId}/edit$`));
    await expect(
      page.getByRole('heading', { name: 'Navigation Flow' }),
    ).toBeVisible();

    await page.goto(projectPage.projectSettingsPath(workspace, workspace.project));
    await openProjectSettingsTab(page, 'Env Vars', 'Env Vars');
    await openProjectSettingsTab(page, 'LLM Integrations', 'LLM Integrations');
    await openProjectSettingsTab(page, 'Members', 'Project Members');
  });
});

async function createFromSidebar(
  page: Page,
  workspace: SeededWorkspace,
  groupLabel: 'Pages' | 'Playgrounds' | 'Flows',
  name: string,
) {
  await openSidebarGroup(page, workspace, groupLabel);
  const group = sidebarGroup(page, groupLabel);
  await group.hover();
  await page
    .getByRole('button', { name: `Create ${groupLabel}`, exact: true })
    .click();

  await expect(
    page.getByRole('heading', { name: `Create ${groupLabel}` }),
  ).toBeVisible();
  const form = page.locator('form[phx-submit="create_resource"]');
  await form.locator('input[name="name"]').fill(name);
  await form.getByRole('button', { name: 'Create' }).click();
}

async function openSidebarGroup(
  page: Page,
  workspace: SeededWorkspace,
  groupLabel: 'Pages' | 'Playgrounds' | 'Flows',
) {
  const sidebar = desktopSidebar(page);
  await expect(sidebar).toBeVisible();

  const group = sidebarGroup(page, groupLabel);
  if (!(await group.isVisible())) {
    await sidebar.getByRole('button', { name: workspace.project.name }).click();
    await expect(group).toBeVisible();
  }

  const isCollapsed = (await group.getAttribute('phx-click')) === 'expand_node';
  if (isCollapsed) {
    await group.click();
  }
}

function sidebarGroup(page: Page, groupLabel: 'Pages' | 'Playgrounds' | 'Flows') {
  return desktopSidebar(page)
    .locator(`button[data-group-label="${groupLabel}"]`)
    .first();
}

function desktopSidebar(page: Page) {
  return page.locator('#app-sidebar-desktop-tree');
}

async function openProjectSettingsTab(
  page: Page,
  tab: 'Env Vars' | 'LLM Integrations' | 'Members',
  heading: string,
) {
  const tabs = page.locator('[data-role="project-settings-tabs"]');
  await tabs.getByRole('link', { name: tab }).click();
  await expect(
    page.getByRole('heading', { name: heading, exact: true }),
  ).toBeVisible();
}
