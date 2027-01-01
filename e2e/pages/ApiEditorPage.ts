import { expect, Locator, Page } from '@playwright/test';
import { startNew } from '../helpers/start';
import { SeededProject, SeededWorkspace } from '../helpers/workspace';

export class ApiEditorPage {
  readonly page: Page;
  readonly chatPanel: Locator;
  readonly reviewBar: Locator;
  readonly editorRegion: Locator;
  readonly requestBuilder: Locator;
  readonly responseViewer: Locator;
  readonly requestBodyEditor: Locator;
  readonly codeContent: Locator;

  constructor(page: Page) {
    this.page = page;
    this.chatPanel = page.locator('[data-component="agent-chat-panel"]').first();
    this.reviewBar = page.locator('[data-role="artifact-review-bar"]');
    this.editorRegion = page.locator('#editor-scroll-region');
    this.requestBuilder = page.locator('#request-builder');
    this.responseViewer = page.locator('#response-viewer');
    this.codeContent = page.locator(
      '#editor-scroll-region .cm-content[contenteditable="true"]',
    );
    this.requestBodyEditor = page.locator(
      '#request-body-editor .cm-content[contenteditable="true"]',
    );
  }

  projectApisPath(
    workspace: SeededWorkspace,
    project: SeededProject = workspace.project,
  ) {
    return `/orgs/${workspace.org.slug}/projects/${project.slug}/apis`;
  }

  async openProjectApis(
    workspace: SeededWorkspace,
    project: SeededProject = workspace.project,
  ) {
    await this.page.goto(this.projectApisPath(workspace, project));
    await expect(
      this.page.getByRole('heading', { name: 'APIs', exact: true }),
    ).toBeVisible();
  }

  async createBlankApi(name: string) {
    await startNew(this.page, new URL(this.page.url()).pathname, 'blank', name);
    await expect(this.page).toHaveURL(/\/apis\/[^/]+\/edit\/chat(?:\?.*)?$/);
    await this.waitForChatEditor();
  }

  async waitForChatEditor() {
    await expect(this.chatPanel).toBeVisible();
  }

  async writeCode(code: string) {
    await this.codeContent.click();
    await this.page.keyboard.press('ControlOrMeta+A');
    await this.page.keyboard.insertText(code);
    await expect(this.page.getByText('Unsaved')).toBeVisible();
  }

  async clickSave() {
    await this.page.getByRole('button', { name: 'Save', exact: true }).click();
  }

  async sendAgentMessage(message: string) {
    await expect(this.chatPanel).toBeVisible();
    await this.chatPanel.locator('input[name="chat_input"]').fill(message);
    await this.chatPanel.getByRole('button', { name: 'Send' }).click();
  }

  async waitForAgentProposal(timeout = 180_000) {
    await expect(this.reviewBar).toBeVisible({ timeout });
    await expect(this.reviewBar).toContainText('API proposal ready');
  }

  async acceptAgentProposal() {
    await this.reviewBar.getByRole('button', { name: 'Accept' }).click();
    await expect(this.page.getByText('Proposal applied')).toBeVisible({
      timeout: 20_000,
    });
    await expect(this.reviewBar).toHaveCount(0);
  }

  async openRunTab() {
    await this.page.getByRole('link', { name: 'Run' }).click();
    await expect(this.page).toHaveURL(/\/edit\/run(?:\?.*)?$/);
    await expect(this.requestBuilder).toBeVisible();
    await expect(this.responseViewer).toBeVisible();
  }

  async setRequestBody(body: string) {
    await this.requestBodyEditor.click();
    await this.page.keyboard.press('ControlOrMeta+A');
    await this.page.keyboard.press('Backspace');
    await this.page.keyboard.insertText(body);
    await this.page.keyboard.press('Tab');
    await this.page.waitForTimeout(500);
  }

  async sendRequest() {
    await this.requestBuilder.getByRole('button', { name: 'Send' }).click();
    await expect(this.responseViewer).toContainText('200', { timeout: 30_000 });
  }
}
