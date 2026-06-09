import { expect, Page } from '@playwright/test';
import { SeededProject, SeededWorkspace } from '../helpers/workspace';

export class IntegrationsPage {
  readonly page: Page;

  constructor(page: Page) {
    this.page = page;
  }

  path(workspace: SeededWorkspace, project: SeededProject = workspace.project) {
    return `/orgs/${workspace.org.slug}/projects/${project.slug}/integrations`;
  }

  async open(workspace: SeededWorkspace, project: SeededProject = workspace.project) {
    await this.page.goto(this.path(workspace, project));
    await expect(
      this.page.getByRole('heading', { name: 'LLM Integrations' }),
    ).toBeVisible();
  }

  async expectNotConfigured() {
    await expect(this.page.locator('[data-role="anthropic-not-configured"]')).toBeVisible();
    await expect(this.page.locator('[data-role="anthropic-configured"]')).toHaveCount(0);
  }

  async saveKey(value: string) {
    const form = this.page.locator('#create-anthropic-key-form');
    await expect(form).toBeVisible();
    await form.getByLabel('Anthropic API key').fill(value);
    await form.getByRole('button', { name: 'Save' }).click();
    await expect(this.page.getByText('Anthropic key saved')).toBeVisible();
    await this.expectConfigured(value);
  }

  async updateKey(value: string) {
    const form = this.page.locator('#update-anthropic-key-form');
    await expect(form).toBeVisible();
    await form.getByLabel('New Anthropic API key').fill(value);
    await form.getByRole('button', { name: 'Update' }).click();
    await expect(this.page.getByText('Anthropic key saved')).toBeVisible();
    await this.expectConfigured(value);
  }

  async removeKey() {
    this.page.once('dialog', (dialog) => dialog.accept());
    await this.page.locator('[data-role="remove-key"]').click();
    await expect(this.page.getByText('Anthropic key removed')).toBeVisible();
    await this.expectNotConfigured();
  }

  async expectConfigured(plaintext: string) {
    const configured = this.page.locator('[data-role="anthropic-configured"]');
    await expect(configured).toBeVisible();
    await expect(configured).toContainText('Configured');
    await expect(configured.locator('[data-role="masked-key"]')).toBeVisible();
    await expect(this.page.locator('main')).not.toContainText(plaintext);
  }
}
