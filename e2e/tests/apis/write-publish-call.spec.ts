import { test, expect } from '@playwright/test';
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
    const question = page.waitForEvent('dialog');
    const leave = page.getByRole('link', { name: 'Publish', exact: true }).click();
    await (await question).dismiss();
    await leave;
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
});
