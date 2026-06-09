import { expect, Locator, Page } from '@playwright/test';

export class SetupPage {
  readonly page: Page;
  readonly appNameInput: Locator;
  readonly publicUrlInput: Locator;
  readonly adminEmailInput: Locator;
  readonly passwordInput: Locator;
  readonly passwordConfirmationInput: Locator;
  readonly organizationNameInput: Locator;

  constructor(page: Page) {
    this.page = page;
    this.appNameInput = page.getByLabel('App name');
    this.publicUrlInput = page.getByLabel('Public URL');
    this.adminEmailInput = page.getByLabel('Admin email');
    this.passwordInput = page.getByLabel('Password (min 12 chars)');
    this.passwordConfirmationInput = page.getByLabel('Confirm password');
    this.organizationNameInput = page.getByLabel('Organization name');
  }

  async openThroughFirstRunRedirect() {
    await this.page.goto('/');
    await expect(this.page).toHaveURL(/\/setup$/);
    await expect(
      this.page.getByRole('heading', { name: 'First-run setup' }),
    ).toBeVisible();
  }

  async fillInstance(appName: string, publicUrl: string) {
    await expect(this.appNameInput).toBeVisible();
    await this.appNameInput.fill(appName);
    await this.publicUrlInput.fill(publicUrl);
    await this.clickNext();
    await expect(
      this.page.getByRole('heading', { name: 'Admin user' }),
    ).toBeVisible();
  }

  async fillAdmin(email: string, password: string) {
    await this.adminEmailInput.fill(email);
    await this.passwordInput.fill(password);
    await this.passwordConfirmationInput.fill(password);
    await this.clickNext();
    await expect(
      this.page.getByRole('heading', { name: 'Organization' }),
    ).toBeVisible();
  }

  async fillOrganization(name: string) {
    await this.organizationNameInput.fill(name);
    await this.clickNext();
    await expect(
      this.page.getByRole('heading', { name: 'Review' }),
    ).toBeVisible();
  }

  async complete() {
    await this.page.getByRole('button', { name: 'Complete setup' }).click();
  }

  private async clickNext() {
    await this.page.getByRole('button', { name: 'Next' }).click();
  }
}
