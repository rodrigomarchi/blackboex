import { expect, Locator, Page } from '@playwright/test';
import { startNew } from '../helpers/start';
import { SeededProject, SeededWorkspace } from '../helpers/workspace';

export class PlaygroundEditorPage {
  readonly page: Page;
  readonly editorRoot: Locator;
  readonly codeContent: Locator;
  readonly outputPanel: Locator;
  readonly historySidebar: Locator;
  readonly chatPanel: Locator;
  readonly reviewBar: Locator;

  constructor(page: Page) {
    this.page = page;
    this.editorRoot = page.locator('#playground-code-editor');
    this.codeContent = page.locator(
      '#playground-code-editor .cm-content[contenteditable="true"]',
    );
    this.outputPanel = page.locator('#output-pane');
    this.historySidebar = page.locator('#history-sidebar');
    this.chatPanel = page
      .locator('[data-component="agent-chat-panel"]')
      .filter({ hasText: 'Playground Agent' });
    this.reviewBar = page.locator('[data-role="artifact-review-bar"]');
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

  async createBlankPlayground(
    workspace: SeededWorkspace,
    project: SeededProject = workspace.project,
  ) {
    await startNew(
      this.page,
      this.projectPlaygroundsPath(workspace, project),
      'blank',
      'Untitled',
    );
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

  async openOutputTab() {
    await this.outputPanel.getByRole('button', { name: 'Output' }).click();
  }

  async openChatTab() {
    await this.outputPanel.getByRole('button', { name: 'Chat' }).click();
    await expect(this.chatPanel).toBeVisible();
  }

  async sendAgentMessage(message: string) {
    await this.openChatTab();
    await this.chatPanel.locator('input[name="message"]').fill(message);
    await this.chatPanel.getByRole('button', { name: 'Send' }).click();
  }

  async waitForAgentProposal(timeout = 180_000) {
    await expect(this.reviewBar).toBeVisible({ timeout });
    await expect(this.reviewBar).toContainText('Playground proposal ready');
  }

  async acceptAgentProposal() {
    await this.reviewBar.getByRole('button', { name: 'Accept' }).click();
    await expect(this.page.getByText('Proposal applied.')).toBeVisible({
      timeout: 15_000,
    });
    await expect(this.reviewBar).toHaveCount(0);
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
