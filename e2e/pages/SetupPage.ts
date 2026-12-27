import { expect, Locator, Page } from '@playwright/test';

export class SetupPage {
  readonly page: Page;
  readonly emailInput: Locator;
  readonly passwordInput: Locator;
  readonly organizationNameInput: Locator;

  constructor(page: Page) {
    this.page = page;
    this.emailInput = page.getByLabel('Email');
    this.passwordInput = page.getByLabel('Password (min 12 chars)');
    this.organizationNameInput = page.getByLabel('Organization name');
  }

  async openThroughFirstRunRedirect() {
    await this.page.goto('/');
    await expect(this.page).toHaveURL(/\/setup$/);
    await expect(
      this.page.getByRole('heading', { name: 'Welcome to Blackboex' }),
    ).toBeVisible();
  }

  async createAccount(email: string, password: string, organization: string) {
    await this.emailInput.fill(email);
    await this.passwordInput.fill(password);
    await this.organizationNameInput.fill(organization);
    await this.page.getByRole('button', { name: 'Create account' }).click();
  }
}
