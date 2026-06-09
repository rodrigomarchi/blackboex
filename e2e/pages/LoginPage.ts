import { expect, Locator, Page } from '@playwright/test';

export class LoginPage {
  readonly page: Page;
  readonly passwordForm: Locator;

  constructor(page: Page) {
    this.page = page;
    this.passwordForm = page.locator('#login_form_password');
  }

  async open() {
    await this.page.goto('/users/log-in');
    await expect(
      this.page.getByRole('heading', { name: 'Log in' }),
    ).toBeVisible();
  }

  async loginWithPassword(email: string, password: string) {
    await this.open();
    await this.passwordForm.getByLabel('Email').fill(email);
    await this.passwordForm.getByLabel('Password').fill(password);
    await this.passwordForm.getByRole('button', { name: /Log in/ }).click();
    await expect(this.page).toHaveURL(/\/orgs\/[^/]+\/projects\/[^/]+/);
  }
}
