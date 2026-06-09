import { expect, Locator, Page } from '@playwright/test';

export class LoginPage {
  readonly page: Page;
  readonly passwordForm: Locator;
  readonly passwordEmailInput: Locator;
  readonly passwordInput: Locator;

  constructor(page: Page) {
    this.page = page;
    this.passwordForm = page.locator('#login_form_password');
    this.passwordEmailInput = this.passwordForm.locator('input[name="user[email]"]');
    this.passwordInput = this.passwordForm.locator('input[type="password"]');
  }

  async open() {
    await this.page.goto('/users/log-in');
    await expect(
      this.page.getByRole('heading', { name: 'Log in' }),
    ).toBeVisible();
  }

  async loginWithPassword(email: string, password: string) {
    await this.open();
    await this.setInputValue(this.passwordEmailInput, email);
    await this.setInputValue(this.passwordInput, password);
    await expect(this.passwordEmailInput).toHaveValue(email);
    await expect(this.passwordInput).toHaveValue(password);
    await this.passwordForm.getByRole('button', { name: /Log in/ }).click();
    await expect(this.page).toHaveURL(/\/orgs\/[^/]+\/projects\/[^/]+/);
  }

  private async setInputValue(input: Locator, value: string) {
    await input.evaluate((element, nextValue) => {
      const field = element as HTMLInputElement;
      field.value = nextValue;
      field.dispatchEvent(new Event('input', { bubbles: true }));
      field.dispatchEvent(new Event('change', { bubbles: true }));
    }, value);
  }
}
