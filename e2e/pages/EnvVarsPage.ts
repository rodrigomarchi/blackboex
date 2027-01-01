import { expect, Locator, Page } from '@playwright/test';
import { SeededProject, SeededWorkspace } from '../helpers/workspace';

export class EnvVarsPage {
  readonly page: Page;

  constructor(page: Page) {
    this.page = page;
  }

  path(workspace: SeededWorkspace, project: SeededProject = workspace.project) {
    return `/orgs/${workspace.org.slug}/projects/${project.slug}/settings/env-vars`;
  }

  async open(workspace: SeededWorkspace, project: SeededProject = workspace.project) {
    await this.page.goto(this.path(workspace, project));
    await expect(
      this.page.getByRole('heading', { name: 'Env Vars', exact: true }),
    ).toBeVisible();
  }

  async create(name: string, value: string) {
    await this.page.getByRole('button', { name: 'New Env Var' }).click();
    const form = this.page.locator('#create-env-var-form');
    await expect(form).toBeVisible();
    await form.getByLabel('Name').fill(name);
    await form.getByLabel('Value').fill(value);
    await form.getByRole('button', { name: 'Create' }).click();
    await expect(this.page.getByText('Env var created')).toBeVisible();
    await this.expectMasked(name, value);
  }

  async update(name: string, value: string) {
    const row = this.row(name);
    await row.getByRole('button', { name: 'Edit' }).click();
    const form = this.page.locator('form[id^="edit-env-var-form-"]');
    await expect(form).toBeVisible();
    await expect(form.getByLabel('Name')).toHaveValue(name);
    await form.getByLabel('New value').fill(value);
    await form.getByRole('button', { name: 'Save' }).click();
    await expect(this.page.getByText('Env var updated')).toBeVisible();
    await this.expectMasked(name, value);
  }

  async delete(name: string) {
    const row = this.row(name);
    await row.getByRole('button', { name: 'Delete' }).click();
    await this.page
      .locator('[data-role="confirm-delete-env-var"]')
      .click();
    await expect(this.page.getByText('Env var deleted')).toBeVisible();
    await expect(this.row(name)).toHaveCount(0);
  }

  async expectMasked(name: string, plaintext: string) {
    const row = this.row(name);
    await expect(row).toBeVisible();
    await expect(row.locator('[data-role="masked-value"]')).toBeVisible();
    await expect(row).not.toContainText(plaintext);
  }

  row(name: string): Locator {
    return this.page
      .getByRole('row')
      .filter({ has: this.page.getByText(name, { exact: true }) });
  }
}
