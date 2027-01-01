import { expect, Locator, Page } from '@playwright/test';
import { startNew } from '../helpers/start';
import { SeededProject, SeededWorkspace } from '../helpers/workspace';

type TiptapTextNode = {
  isText: boolean;
  text?: string;
};

type TiptapSelectionChain = {
  focus: () => TiptapSelectionChain;
  setTextSelection: (selection: { from: number; to: number }) => TiptapSelectionChain;
  run: () => boolean;
};

type TiptapSelectionEditor = {
  state: {
    doc: {
      descendants: (
        callback: (node: TiptapTextNode, pos: number) => boolean | void,
      ) => void;
    };
  };
  chain: () => TiptapSelectionChain;
};

type TiptapEditorRoot = HTMLElement & {
  __blackboexTiptapEditor?: TiptapSelectionEditor;
};

export class PageEditorPage {
  readonly page: Page;
  readonly titleInput: Locator;
  readonly tiptapRoot: Locator;
  readonly editor: Locator;
  readonly sidebarTree: Locator;
  readonly saveIndicator: Locator;
  readonly chatPanel: Locator;
  readonly reviewBar: Locator;

  constructor(page: Page) {
    this.page = page;
    this.titleInput = page.getByPlaceholder('Untitled');
    this.tiptapRoot = page.locator('#page-tiptap-editor');
    this.editor = page.locator('#page-tiptap-editor [contenteditable="true"]');
    this.sidebarTree = page.getByTestId('sidebar-tree');
    this.saveIndicator = page.getByText('Saved', { exact: true });
    this.chatPanel = page
      .locator('[data-component="agent-chat-panel"]')
      .filter({ hasText: 'Page Assistant' });
    this.reviewBar = page.locator('[data-role="artifact-review-bar"]');
  }

  projectPagesPath(workspace: SeededWorkspace, project = workspace.project) {
    return `/orgs/${workspace.org.slug}/projects/${project.slug}/pages`;
  }

  pageEditPath(
    workspace: SeededWorkspace,
    slug: string,
    project: SeededProject = workspace.project,
  ) {
    return `${this.projectPagesPath(workspace, project)}/${slug}/edit`;
  }

  async createBlankPage(
    workspace: SeededWorkspace,
    project: SeededProject = workspace.project,
  ) {
    await startNew(
      this.page,
      this.projectPagesPath(workspace, project),
      'blank',
      'Untitled',
    );
    await expect(this.page).toHaveURL(/\/pages\/[^/]+\/edit$/);
    await this.waitForEditor();
  }

  async openPage(
    workspace: SeededWorkspace,
    slug: string,
    project: SeededProject = workspace.project,
  ) {
    await this.page.goto(this.pageEditPath(workspace, slug, project));
    await this.waitForEditor();
  }

  currentPageSlug() {
    const match = this.page.url().match(/\/pages\/([^/?#]+)\/edit/);
    if (!match) throw new Error(`Could not find page slug in ${this.page.url()}`);
    return match[1];
  }

  async waitForEditor() {
    await expect(this.tiptapRoot).toBeVisible();
    await expect(this.editor).toBeVisible();
  }

  async renameTitle(title: string) {
    await this.titleInput.fill(title);
    await this.titleInput.press('Enter');
    await expect(this.page.getByText('Title saved')).toBeVisible();
  }

  async replaceContent(content: string) {
    await this.editor.click();
    await this.page.keyboard.press('ControlOrMeta+A');
    await this.page.keyboard.type(content);
    await expect(this.editor).toContainText(content);

    await this.saveContentNow();
  }

  async pasteMarkdownContent(markdown: string, expectedText: string) {
    await this.editor.click();
    await this.page.keyboard.press('ControlOrMeta+A');
    await this.page.keyboard.press('Backspace');
    await this.editor.evaluate(
      (element, value) => {
        const data = new DataTransfer();
        data.setData('text/plain', value);
        element.dispatchEvent(
          new ClipboardEvent('paste', {
            bubbles: true,
            cancelable: true,
            clipboardData: data,
          }),
        );
      },
      markdown,
    );
    await expect(this.editor).toContainText(expectedText);

    await this.saveContentNow();
  }

  async saveContentNow() {
    await this.page.keyboard.press('ControlOrMeta+S');
    await this.page
      .getByText('Saving...', { exact: true })
      .waitFor({ state: 'visible', timeout: 1000 })
      .catch(() => {});
    await expect(this.saveIndicator).toBeVisible({ timeout: 5000 });
  }

  async sendAgentMessage(message: string) {
    await expect(this.chatPanel).toBeVisible();
    await this.chatPanel.locator('input[name="message"]').fill(message);
    await this.chatPanel.getByRole('button', { name: 'Send' }).click();
  }

  async waitForAgentProposal(timeout = 180_000) {
    await expect(this.reviewBar).toBeVisible({ timeout });
    await expect(this.reviewBar).toContainText('Page proposal ready');
  }

  async acceptAgentProposal() {
    await this.reviewBar.getByRole('button', { name: 'Accept' }).click();
    await expect(this.page.getByText('Proposal applied.')).toBeVisible({
      timeout: 15_000,
    });
    await expect(this.reviewBar).toHaveCount(0);
  }

  async selectText(text: string) {
    await this.tiptapRoot.evaluate((root, target) => {
      const editor = (root as TiptapEditorRoot).__blackboexTiptapEditor;
      if (!editor) {
        throw new Error('Tiptap editor instance is not exposed on the hook root');
      }

      let selection: { from: number; to: number } | null = null;
      editor.state.doc.descendants((node, pos) => {
        if (!node.isText || typeof node.text !== 'string') return;

        const offset = node.text.indexOf(target);
        if (offset === -1) return;

        selection = {
          from: pos + offset,
          to: pos + offset + target.length,
        };
        return false;
      });

      if (!selection) {
        throw new Error(`Could not find text "${target}" in the Tiptap document`);
      }

      editor.chain().focus().setTextSelection(selection).run();
    }, text);
    await expect(this.page.locator('.tiptap-bubble-menu')).toBeVisible();
  }

  async clickBubbleAction(action: string) {
    await this.page
      .locator(`.tiptap-bubble-menu button[data-action="${action}"]`)
      .click();
  }

  async applyBubbleAction(text: string, action: string) {
    await this.selectText(text);
    await this.clickBubbleAction(action);
  }

  async openSlashMenu() {
    await this.editor.click();
    await this.page.keyboard.type('/');
    await expect(this.page.locator('.slash-command-menu')).toBeVisible();
  }

  async runSlashCommand(query: string, title: string) {
    await this.editor.click();
    await this.page.keyboard.type(`/${query}`);
    const item = this.page
      .locator('.slash-command-menu .slash-item')
      .filter({ hasText: title })
      .first();

    await expect(item).toBeVisible();
    await item.dispatchEvent('mousedown');
  }

  async toggleStatusTo(status: 'draft' | 'published') {
    const opposite = status === 'published' ? 'draft' : 'published';

    if (await this.page.getByText(status, { exact: true }).isVisible()) {
      return;
    }

    await this.page.getByText(opposite, { exact: true }).click();
    await expect(this.page.getByText(status, { exact: true })).toBeVisible();
  }

  async expandProjectAndPages(projectName: string) {
    await expect(this.sidebarTree).toBeVisible();
    const pagesGroup = this.sidebarTree
      .locator('button[data-group-label="Pages"]')
      .first();

    if (!(await pagesGroup.isVisible())) {
      await this.sidebarTree.getByRole('button', { name: projectName }).click();
      await expect(pagesGroup).toBeVisible();
    }

    if ((await pagesGroup.getAttribute('phx-click')) === 'expand_node') {
      await pagesGroup.click();
    }
  }

  async openCreateRootPageModal() {
    const pagesGroup = this.sidebarTree
      .locator('button[data-group-label="Pages"]')
      .first();

    await pagesGroup.hover();
    await this.sidebarTree.locator('button[aria-label="Create Pages"]').click();
  }
}
