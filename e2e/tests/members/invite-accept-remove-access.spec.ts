import { test, expect, Page } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';
import { PageEditorPage } from '../../pages/PageEditorPage';

test.describe('@feature:members Members and invitations', () => {
  test('invites a user, accepts through the emailed link, grants project access, then removes access', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    const invitedEmail = `invited-${Date.now()}@example.com`;
    const invitedPassword = 'invited-password-123';

    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const pageEditor = new PageEditorPage(page);
    await pageEditor.createBlankPage(workspace);
    await pageEditor.renameTitle('Member Access Page');
    await pageEditor.replaceContent('member access content');
    const pageSlug = pageEditor.currentPageSlug();

    await page.goto(`/orgs/${workspace.org.slug}/members`);
    await expect(page.getByRole('heading', { name: 'Members' })).toBeVisible();
    await page.getByRole('button', { name: 'Invite member' }).click();

    const inviteForm = page.locator('#invite-form');
    await expect(inviteForm).toBeVisible();
    await inviteForm.getByLabel('Email').fill(invitedEmail);
    await inviteForm.getByLabel('Role').selectOption('admin');
    await inviteForm.getByRole('button', { name: 'Create invitation' }).click();
    await expect(page.getByText('Invitation emailed')).toBeVisible();

    const invitationPath = await findInvitationPath(page, invitedEmail);
    await expect(page.getByLabel('Invitation link')).toHaveValue(
      new RegExp(`${invitationPath}$`),
    );
    await page.getByRole('button', { name: 'Done' }).click();

    await page.getByRole('link', { name: 'Log out' }).click();
    await page.goto(invitationPath);
    await expect(page.getByRole('heading', { name: "You're invited" })).toBeVisible();
    await page.getByLabel('Password (min 12 chars)').fill(invitedPassword);
    await page.getByLabel('Confirm password').fill(invitedPassword);
    await page.getByRole('button', { name: 'Accept invitation' }).click();
    await expect(page).toHaveURL(/\/orgs\/[^/]+\/projects\/[^/]+/);

    await pageEditor.openPage(workspace, pageSlug);
    await expect(pageEditor.titleInput).toHaveValue('Member Access Page');
    await expect(pageEditor.editor).toContainText('member access content');

    await page.getByRole('link', { name: 'Log out' }).click();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    await page.goto(`/orgs/${workspace.org.slug}/members`);
    const memberRow = page
      .getByRole('row')
      .filter({ has: page.getByText(invitedEmail, { exact: true }) });
    await expect(memberRow).toBeVisible();
    await memberRow.getByRole('button', { name: 'Remove' }).click();
    await page.getByRole('alertdialog').getByRole('button', { name: 'Remove' }).click();
    await expect(memberRow).toHaveCount(0);

    await page.getByRole('link', { name: 'Log out' }).click();
    await new LoginPage(page).loginWithPassword(invitedEmail, invitedPassword);
    await page.goto(
      `/orgs/${workspace.org.slug}/projects/${workspace.project.slug}/pages/${pageSlug}/edit`,
    );
    await expect(page.getByText('This page is not here')).toBeVisible();
  });
});

async function findInvitationPath(page: Page, email: string) {
  const response = await page.request.get('/dev/mailbox/json');
  expect(response.status()).toBe(200);

  const body = await response.json();
  const message = body.data.find((emailMessage: { to: string[] }) =>
    emailMessage.to.some((recipient) => recipient.includes(email)),
  );

  if (!message?.text_body) {
    throw new Error(`Invitation email for ${email} was not found.`);
  }

  const match = message.text_body.match(/https?:\/\/[^/]+(\/invitations\/[A-Za-z0-9_-]+)/);
  if (!match) {
    throw new Error(`Invitation link was not found in email for ${email}.`);
  }

  return match[1];
}
