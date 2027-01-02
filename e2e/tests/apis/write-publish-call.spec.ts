import { test, expect } from '@playwright/test';
import { shot } from '../../helpers/shots';
import { seedWorkspace } from '../../helpers/workspace';
import { ApiEditorPage } from '../../pages/ApiEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:apis APIs', () => {
  test('a person writes an API, publishes it, and another system calls it', async ({
    page,
    request,
  }) => {
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new ApiEditorPage(page);
    await editor.openProjectApis(workspace);
    await editor.createBlankApi('Double');

    // Code that does not compile is not saved, and says why
    await editor.writeCode('def handle(params), do: %{double: params["n"] * }');
    await editor.clickSave();
    await expect(page.getByRole('alert')).toContainText(
      'Not saved: the code does not compile',
    );

    // Leaving asks first, and "no" stays with the text
    await page.getByRole('link', { name: 'Publish', exact: true }).click();
    const question = page.getByRole('alertdialog', { name: 'Leave without saving?' });
    await question.getByRole('button', { name: 'Cancel' }).click();
    await expect(question).toBeHidden();
    await expect(editor.codeContent).toContainText('double');

    await editor.writeCode('def handle(params), do: %{double: params["n"] * 2}');
    await editor.clickSave();
    await expect(page.getByText('Saved. The code compiles')).toBeVisible({
      timeout: 30_000,
    });

    await page.getByRole('link', { name: 'Publish', exact: true }).click();
    await page.getByRole('button', { name: 'Publish API' }).click();
    const banner = page.getByText("Copy this key now").locator('..');
    const key = (await banner.locator('code, pre').first().innerText()).trim();

    const slug = new URL(page.url()).pathname.split('/apis/')[1].split('/')[0];
    const address = `/api/${workspace.org.slug}/${workspace.project.slug}/${slug}`;

    const refused = await request.post(address, { data: { n: 21 } });
    expect(refused.status()).toBe(401);

    const answer = await request.post(address, {
      data: { n: 21 },
      headers: { authorization: `Bearer ${key}` },
    });
    expect(await answer.json()).toEqual({ double: 42 });
  });

  test('a person adds a file, gives it another name, and deletes it', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );
    const editor = new ApiEditorPage(page);
    await editor.openProjectApis(workspace);
    await editor.createBlankApi('Prices');
    const file = (name: string) => page.getByRole('treeitem', { name }).last();

    await page.getByRole('button', { name: 'New file' }).click();
    const dialog = page.getByRole('dialog', { name: 'New file' });
    await shot(page, 'api-new-file');
    await dialog.getByLabel('Name').fill('Price Rules');
    await expect(dialog).toContainText('/src/price_rules.ex');
    await dialog.getByRole('button', { name: 'Create file' }).click();
    await expect(editor.codeContent).toContainText('defmodule PriceRules');

    // The code of the other file uses it, and both are saved together
    await page.locator('[phx-value-path="/src/handler.ex"]').click();
    await editor.writeCode(
      'def handle(_params), do: %{result: PriceRules.total(2, 10)}',
    );
    await shot(page, 'api-files');
    await editor.clickSave();
    await expect(page.getByText('Saved. The code compiles')).toBeVisible({
      timeout: 30_000,
    });

    await file('price_rules.ex').click();
    await page.getByRole('button', { name: 'Rename price_rules.ex' }).click();
    const rename = page.getByRole('dialog', { name: 'Rename price_rules.ex' });
    await rename.getByLabel('Name').fill('taxes');
    await rename.getByRole('button', { name: 'Rename' }).click();
    await expect(file('taxes.ex')).toBeVisible();
    await expect(file('price_rules.ex')).toBeHidden();
    await editor.clickSave();
    await expect(page.getByTitle('Not saved')).toHaveCount(0);

    // The handler still uses it: the code without it does not compile
    await page.getByRole('button', { name: 'Delete taxes.ex' }).click();
    await page
      .getByRole('alertdialog')
      .getByRole('button', { name: 'Delete file' })
      .click();
    await expect(file('taxes.ex')).toBeHidden();
    await editor.clickSave();
    await expect(page.getByRole('alert')).toContainText('does not compile');
    await page.getByRole('button', { name: 'Discard' }).click();
    await expect(file('taxes.ex')).toBeVisible();

    await page.reload();
    await expect(file('taxes.ex')).toBeVisible();
  });
});
