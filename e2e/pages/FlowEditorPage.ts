import { expect, Locator, Page } from '@playwright/test';
import { shot } from '../helpers/shots';
import { startNew } from '../helpers/start';
import {
  SeededFlow,
  SeededProject,
  SeededWorkspace,
  Webhook,
} from '../helpers/workspace';

export class FlowEditorPage {
  readonly page: Page;
  readonly root: Locator;
  readonly canvas: Locator;
  readonly palette: Locator;
  readonly runDrawer: Locator;
  readonly executionsDrawer: Locator;
  readonly jsonModal: Locator;
  readonly propertiesDrawer: Locator;

  constructor(page: Page) {
    this.page = page;
    this.root = page.getByTestId('flow-editor');
    this.canvas = page.getByTestId('flow-canvas');
    this.palette = page.getByTestId('flow-node-palette');
    this.runDrawer = page.getByTestId('flow-run-drawer');
    this.executionsDrawer = page.getByTestId('flow-executions-drawer');
    this.jsonModal = page.getByRole('dialog', {
      name: 'Flow Definition (JSON)',
    });
    this.propertiesDrawer = page.getByTestId('flow-properties-drawer');
  }

  projectFlowsPath(workspace: SeededWorkspace, project = workspace.project) {
    return `/orgs/${workspace.org.slug}/projects/${project.slug}/flows`;
  }

  flowEditPath(
    workspace: SeededWorkspace,
    flowId: string,
    project: SeededProject = workspace.project,
  ) {
    return `${this.projectFlowsPath(workspace, project)}/${flowId}/edit`;
  }

  async openFlowsIndex(
    workspace: SeededWorkspace,
    project: SeededProject = workspace.project,
  ) {
    await this.page.goto(this.projectFlowsPath(workspace, project));
    await expect(
      this.page.getByRole('heading', { name: 'Flows', exact: true }),
    ).toBeVisible();
  }

  async openFlow(
    workspace: SeededWorkspace,
    flow: SeededFlow,
    project: SeededProject = workspace.project,
  ) {
    await this.page.goto(this.flowEditPath(workspace, flow.id, project));
    await this.waitForEditor();
  }

  async createBlankFlow(
    workspace: SeededWorkspace,
    name: string,
    project: SeededProject = workspace.project,
  ) {
    await startNew(
      this.page,
      this.projectFlowsPath(workspace, project),
      'blank',
      name,
    );
    await expect(this.page).toHaveURL(/\/flows\/[^/]+\/edit$/);
    await this.waitForEditor();
    await expect(this.page.getByRole('heading', { name })).toBeVisible();

    return {
      id: this.currentFlowId(),
      name,
      slug: '',
      description: null,
      status: 'draft',
      webhook: await this.webhook(),
    } satisfies SeededFlow;
  }

  async createTemplateFlow(
    workspace: SeededWorkspace,
    templateName: string,
    name: string,
    project: SeededProject = workspace.project,
    categoryName?: string,
  ) {
    await this.page.goto(`${this.projectFlowsPath(workspace, project)}/new`);
    if (categoryName) {
      await this.page.getByRole('link', { name: categoryName, exact: true }).click();
    }
    await this.page.getByText(templateName, { exact: true }).click();
    await this.page.locator('#start-form input[name="name"]').fill(name);
    await this.page.locator('#start-form button[type="submit"]').click();
    await expect(this.page).toHaveURL(/\/flows\/[^/]+\/edit$/);
    await this.waitForEditor();
    await expect(this.page.getByRole('heading', { name })).toBeVisible();

    return {
      id: this.currentFlowId(),
      name,
      slug: '',
      description: null,
      status: 'draft',
      webhook: await this.webhook(),
    } satisfies SeededFlow;
  }

  currentFlowId() {
    const match = this.page.url().match(/\/flows\/([^/?#]+)\/edit/);
    if (!match) throw new Error(`Could not find flow id in ${this.page.url()}`);
    return match[1];
  }

  /** The address and the secret of the flow, as a person reads them in Automation. */
  async webhook(): Promise<Webhook> {
    const drawer = this.page.getByTestId('flow-automation-drawer');
    await this.page.getByTestId('flow-action-automation').click();
    const url = await drawer
      .locator('[data-role="flow-webhook"] [data-role="url"]')
      .innerText();
    await drawer.getByTestId('flow-webhook-show').click();
    const secret = await drawer.getByTestId('flow-webhook-secret').inputValue();
    await shot(this.page, 'flow-webhook-secret');
    await this.page
      .locator('[phx-click="close_automation_drawer"]')
      .first()
      .click();
    await expect(drawer).toBeHidden();
    return { path: new URL(url).pathname, secret };
  }

  callWebhook({ path, secret }: Webhook, data: object) {
    return this.page.request.post(path, {
      data,
      headers: { authorization: `Bearer ${secret}` },
    });
  }

  async activateFlow() {
    await this.page.getByTestId('flow-action-activate').click();
    await expect(this.page.getByText('Flow activated.')).toBeVisible();
  }

  async waitForEditor() {
    await expect(this.root).toBeVisible();
    await expect(this.canvas).toBeVisible();
    await expect(this.palette).toBeVisible();
  }

  async expectPaletteNodeTypes(nodeTypes: readonly string[]) {
    for (const nodeType of nodeTypes) {
      await expect(
        this.palette.getByTestId(`flow-palette-node-${nodeType}`),
      ).toBeVisible();
    }
  }

  async expectCanvasNodeLabels(labels: readonly string[]) {
    for (const label of labels) {
      await expect(
        this.canvas
          .locator('[data-testid="flow-canvas-node"]')
          .filter({ hasText: label }),
      ).toBeVisible();
    }
  }

  async expectCanvasNodeTypes(nodeTypes: readonly string[]) {
    for (const nodeType of nodeTypes) {
      await expect(
        this.canvas
          .locator(
            `[data-testid="flow-canvas-node"][data-node-type="${nodeType}"]`,
          )
          .first(),
      ).toBeVisible();
    }
  }

  async addNodeFromPalette(
    nodeType: string,
    position: { x: number; y: number },
  ) {
    const existingCount = await this.canvas
      .locator(`[data-testid="flow-canvas-node"][data-node-type="${nodeType}"]`)
      .count();

    await this.palette
      .getByTestId(`flow-palette-node-${nodeType}`)
      .dragTo(this.canvas, { targetPosition: position });

    await expect(
      this.canvas.locator(
        `[data-testid="flow-canvas-node"][data-node-type="${nodeType}"]`,
      ),
    ).toHaveCount(existingCount + 1);

    // The panel of the new step opens, and the canvas gets smaller
    await this.propertiesDrawer.getByTitle('Close').click();
    await expect(this.propertiesDrawer).toBeHidden();
  }

  async connectNodes(
    sourceType: string,
    targetType: string,
    sourceLabel?: string,
    targetLabel?: string,
  ) {
    const source = await this.drawflowNode(sourceType, sourceLabel).last();
    const target = await this.drawflowNode(targetType, targetLabel).last();
    const output = source.locator('.outputs .output.output_1').first();
    const input = target.locator('.inputs .input.input_1').first();

    await expect(output).toBeVisible();
    await expect(input).toBeVisible();

    const outputBox = await output.boundingBox();
    const inputBox = await input.boundingBox();
    if (!outputBox || !inputBox) {
      throw new Error(
        `Could not locate ports for ${sourceType} -> ${targetType}.`,
      );
    }

    const start = {
      x: outputBox.x + outputBox.width / 2,
      y: outputBox.y + outputBox.height / 2,
    };
    const end = {
      x: inputBox.x + inputBox.width / 2,
      y: inputBox.y + inputBox.height / 2,
    };

    await this.page.mouse.move(start.x, start.y);
    await this.page.mouse.down();
    await this.page.mouse.move(end.x, end.y, { steps: 12 });
    await this.page.mouse.up();
    await this.page.waitForTimeout(250);
  }

  async selectCanvasNode(nodeType: string, label?: string) {
    const node = this.canvasNode(nodeType, label).first();
    await expect(node).toBeVisible();
    await node.click();
    await expect(this.propertiesDrawer).toBeVisible();
    await expect(this.propertiesDrawer).toHaveAttribute(
      'data-node-type',
      nodeType,
    );
  }

  async setTextProperty(field: string, value: string) {
    const control = this.propertiesDrawer.getByTestId(`flow-prop-${field}`);
    await expect(control).toBeVisible();
    await control.click();
    await control.fill(value);
    await this.propertiesDrawer.click({ position: { x: 12, y: 12 } });
    await this.page.waitForTimeout(300);
  }

  async setSelectProperty(field: string, value: string) {
    const control = this.propertiesDrawer.getByTestId(`flow-prop-${field}`);
    await expect(control).toBeVisible();
    await control.selectOption(value);
    await control.evaluate((element, nextValue) => {
      const select = element as HTMLSelectElement;
      select.value = nextValue;
      select.dispatchEvent(new Event('input', { bubbles: true }));
      select.dispatchEvent(new Event('change', { bubbles: true }));
    }, value);
    await this.propertiesDrawer.click({ position: { x: 12, y: 12 } });
    await this.page.waitForTimeout(250);
  }

  async setCodeProperty(field: string, value: string) {
    const editor = this.propertiesDrawer.locator(
      `[id^="code-editor-"][id$="-${field}"] .cm-content[contenteditable="true"]`,
    );
    await expect(editor).toBeVisible();
    await editor.click();
    await this.page.keyboard.press('ControlOrMeta+A');
    await this.page.keyboard.press('Backspace');
    await this.page.keyboard.insertText(value);
    await expect(editor).toContainText(value.split('\n')[0]);
    await this.propertiesDrawer.click({ position: { x: 12, y: 12 } });
    await this.page.waitForTimeout(400);
  }

  async selectPropertiesTab(label: string) {
    await this.propertiesDrawer.getByRole('button', { name: label }).click();
    await this.page.waitForTimeout(150);
  }

  /** What is in the menu of the header. */
  async chooseMore(action: string) {
    await this.page.getByTestId('flow-more').click();
    await this.page.getByTestId(`flow-action-${action}`).click();
  }

  async openJsonPreview() {
    await this.chooseMore('json');
    await expect(this.jsonModal).toBeVisible();
  }

  async jsonPreviewValue() {
    const value = await this.page
      .locator('#code-editor-json-preview')
      .getAttribute('data-value');

    if (!value) throw new Error('JSON preview did not expose a data-value.');
    return value;
  }

  async closeJsonPreview() {
    // A click in the text is to select it, and Escape is to leave
    await this.jsonModal.locator('.cm-content').click();
    await expect(this.jsonModal).toBeVisible();
    await this.page.keyboard.press('Escape');
    await expect(this.jsonModal).toBeHidden();
  }

  async saveDefinition() {
    await this.page.getByTestId('flow-action-save').click();
    await expect(this.page.getByText('Saved', { exact: true })).toBeVisible();
  }

  async runFromDrawer(input: Record<string, unknown>) {
    await this.dismissFlashes();
    await this.page.getByTestId('flow-action-run').click();
    await expect(this.runDrawer).toBeVisible();
    if ((await this.page.locator('#run-json').count()) > 0)
      await this.writeRunJson(JSON.stringify(input));
    else await this.fillRunFields(input);
    await this.page.getByTestId('flow-run-execute').click();
    await expect(this.executionsDrawer).toBeVisible({ timeout: 30_000 });
    await expect(this.page).toHaveURL(/\/flows\/[^/]+\/edit\?execution=/);
  }

  /** The fields of the Start step have only what `input` says. */
  async fillRunFields(input: Record<string, unknown>) {
    const form = this.page.locator('#run-form');
    const names = await form
      .locator('[name^="answers["]')
      .evaluateAll((fields) => [
        ...new Set(fields.map((field) => field.getAttribute('name') ?? '')),
      ]);

    for (const name of names) {
      const value = input[name.slice('answers['.length, -1)];
      const text = Array.isArray(value) ? value.join('\n') : String(value ?? '');
      const field = form.locator(`[name="${name}"]`);
      const pill = form.locator(`input[type="radio"][name="${name}"][value="${text}"]`);

      if ((await field.count()) === 1) await field.fill(text);
      else if ((await pill.count()) > 0) await pill.check({ force: true });
    }
  }

  async writeRunJson(text: string) {
    const editor = this.page.locator(
      '#run-json .cm-content[contenteditable="true"]',
    );
    await editor.click();
    await this.page.keyboard.press('ControlOrMeta+A');
    await this.page.keyboard.press('Backspace');
    await this.page.keyboard.insertText(text);
    await expect(editor).toContainText(text);
    await this.page.waitForTimeout(250);
  }

  async openHistory() {
    await this.page.getByTestId('flow-action-history').click();
    await expect(this.executionsDrawer).toBeVisible();
  }

  async selectFirstExecution() {
    const firstRow = this.executionsDrawer
      .getByTestId('flow-execution-row')
      .first();
    await expect(firstRow).toBeVisible();
    await firstRow.click();
    await expect(this.executionsDrawer).toContainText('Execution');
  }

  async expectExecutionStatus(status: string) {
    await expect(
      this.executionsDrawer.getByTestId('flow-execution-status'),
    ).toContainText(status);
  }

  async expectTimelineNodes(labels: readonly string[]) {
    for (const label of labels) {
      await expect(
        this.executionsDrawer
          .getByTestId('flow-execution-node-row')
          .filter({ hasText: label }),
      ).toBeVisible();
    }
  }

  private canvasNode(nodeType: string, label?: string) {
    let locator = this.canvas.locator(
      `[data-testid="flow-canvas-node"][data-node-type="${nodeType}"]`,
    );
    if (label) locator = locator.filter({ hasText: label });
    return locator;
  }

  private drawflowNode(nodeType: string, label?: string) {
    let locator = this.canvas.locator(`.drawflow-node.${nodeType}`);
    if (label) locator = locator.filter({ hasText: label });
    return locator;
  }

  async dismissFlashes() {
    const flashes = this.page.locator('#flash-group [role="alert"]');
    const count = await flashes.count();
    for (let index = 0; index < count; index += 1) {
      const flash = flashes.nth(index);
      if (await flash.isVisible()) await flash.click();
    }
  }
}
