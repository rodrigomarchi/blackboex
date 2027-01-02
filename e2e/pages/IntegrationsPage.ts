import { expect, Page } from '@playwright/test';
import { SeededProject, SeededWorkspace } from '../helpers/workspace';

export class IntegrationsPage {
  readonly page: Page;

  constructor(page: Page) {
    this.page = page;
  }

  path(workspace: SeededWorkspace, project: SeededProject = workspace.project) {
    return `/orgs/${workspace.org.slug}/projects/${project.slug}/settings/integrations`;
  }

  async open(workspace: SeededWorkspace, project: SeededProject = workspace.project) {
    await this.page.goto(this.path(workspace, project));
    await expect(
      this.page.getByRole('heading', { name: 'LLM Integrations' }),
    ).toBeVisible();
    await this.page.waitForSelector('.phx-connected');
  }

  row(provider: string) {
    return this.page.locator('#llm-integrations tr', {
      has: this.page.locator(`[data-provider="${provider}"]`),
    });
  }

  async expectNotConfigured() {
    await expect(this.page.locator('[data-role="llm-empty"]')).toBeVisible();
    await expect(this.page.locator('#llm-integrations')).toHaveCount(0);
  }

  async saveKey(value: string, provider = 'anthropic', model = 'claude-sonnet-5-6') {
    const form = this.page.locator('#llm-integration-form');
    await form.locator('#integration_provider').selectOption(provider);
    await form.getByLabel('Model', { exact: true }).fill(model);
    await form.getByLabel('API key').fill(value);
    await form.getByRole('button', { name: 'Save' }).click();
    await expect(this.page.getByText('Integration saved')).toBeVisible();
    await this.expectConfigured(value, provider);
  }

  // The option is in a closed section, which must stay open once the user opens it
  async setMaxTokens(value: string, provider = 'anthropic') {
    await this.row(provider).getByRole('button', { name: 'Edit' }).click();
    await this.page.getByText('Generation', { exact: true }).click();
    await this.page.getByLabel('Max tokens', { exact: true }).fill(value);
    await this.page.getByRole('button', { name: 'Save' }).click();
    await expect(this.page.getByText('Integration saved')).toBeVisible();
    await expect(this.row(provider)).toContainText('1 option set');
  }

  async expectMaxTokens(value: string, provider = 'anthropic') {
    await this.row(provider).getByRole('button', { name: 'Edit' }).click();
    await expect(this.page.getByLabel('Max tokens', { exact: true })).toHaveValue(value);
  }

  async use(provider: string) {
    await this.row(provider).getByRole('button', { name: 'Use' }).click();
    await expect(this.row(provider)).toContainText('Active');
  }

  async remove(provider: string) {
    await this.row(provider).getByRole('button', { name: 'Remove' }).click();
    await this.page.getByRole('alertdialog').getByRole('button', { name: 'Remove' }).click();
    await expect(this.row(provider)).toHaveCount(0);
  }

  async expectConfigured(plaintext: string, provider = 'anthropic') {
    await expect(this.row(provider).locator('[data-role="masked-key"]')).toContainText('...');
    await expect(this.page.locator('main')).not.toContainText(plaintext);
  }
}
