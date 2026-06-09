import { expect, Locator, Page } from '@playwright/test';
import { SeededProject, SeededWorkspace } from '../helpers/workspace';

export class PlaygroundEditorPage {
  readonly page: Page;
  readonly editorRoot: Locator;
  readonly codeContent: Locator;
  readonly outputPanel: Locator;
  readonly historySidebar: Locator;

  constructor(page: Page) {
    this.page = page;
    this.editorRoot = page.locator('#playground-code-editor');
    this.codeContent = page.locator(
      '#playground-code-editor .cm-content[contenteditable="true"]',
    );
    this.outputPanel = page.locator('#output-pane');
    this.historySidebar = page.locator('#history-sidebar');
  }

  projectPlaygroundsPath(workspace: SeededWorkspace, project = workspace.project) {
    return `/orgs/${workspace.org.slug}/projects/${project.slug}/playgrounds`;
  }

  playgroundEditPath(
    workspace: SeededWorkspace,
    slug: string,
    project: SeededProject = workspace.project,
  ) {
    return `${this.projectPlaygroundsPath(workspace, project)}/${slug}/edit`;
  }

  pageTitle(title: string) {
    return this.page.getByRole('heading', { name: title });
  }

  async openProjectPlaygrounds(
    workspace: SeededWorkspace,
    project: SeededProject = workspace.project,
  ) {
    await this.page.goto(this.projectPlaygroundsPath(workspace, project));
    await expect(this.page).toHaveURL(/\/playgrounds\/[^/]+\/edit$/);
    await this.waitForEditor();
  }

  async openPlayground(
    workspace: SeededWorkspace,
    slug: string,
    project: SeededProject = workspace.project,
  ) {
    await this.page.goto(this.playgroundEditPath(workspace, slug, project));
    await this.waitForEditor();
  }

  currentPlaygroundSlug() {
    const match = this.page.url().match(/\/playgrounds\/([^/?#]+)\/edit/);
    if (!match) {
      throw new Error(`Could not find playground slug in ${this.page.url()}`);
    }
    return match[1];
  }

  async waitForEditor() {
    await expect(this.editorRoot).toBeVisible();
    await expect(this.codeContent).toBeVisible();
    await expect(
      this.outputPanel.getByRole('button', { name: 'Output' }),
    ).toBeVisible();
  }

  async replaceCode(code: string) {
    await this.codeContent.click();
    await this.page.keyboard.press('ControlOrMeta+A');
    await this.page.keyboard.press('Backspace');
    await this.page.keyboard.insertText(code);

    const firstLine = code.split('\n')[0];
    if (firstLine) {
      await expect(this.codeContent).toContainText(firstLine);
    }

    await this.waitForDebouncedCodeSync();
  }

  async runCode() {
    await this.page.getByRole('button', { name: /^Run$/ }).click();
  }

  async saveCode() {
    await this.waitForDebouncedCodeSync();
    await this.page.getByRole('button', { name: 'Save' }).click();
    await expect(this.page.getByText('Saved', { exact: true })).toBeVisible();
  }

  async formatCode() {
    await this.waitForDebouncedCodeSync();
    await this.codeContent.click();
    await this.page.keyboard.press('ControlOrMeta+Shift+F');
  }

  async selectHistoryRun(runNumber: number) {
    await this.historySidebar
      .getByText(`#${runNumber}`, { exact: true })
      .click();
  }

  private async waitForDebouncedCodeSync() {
    await this.page.waitForTimeout(400);
  }
}
