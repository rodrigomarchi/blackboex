import { test, expect, Locator, Page } from '@playwright/test';
import { startNew } from '../../helpers/start';
import { seedWorkspace } from '../../helpers/workspace';
import { ApiEditorPage } from '../../pages/ApiEditorPage';
import { LoginPage } from '../../pages/LoginPage';

const PHONE = { width: 390, height: 844 };

test.use({ viewport: PHONE });

/** The whole width of the element is on the screen, and it has room to be used. */
async function fits(element: Locator, atLeast: number) {
  await element.scrollIntoViewIfNeeded();
  await expect
    .poll(async () => {
      const box = await element.boundingBox();
      return (
        box !== null &&
        box.width >= atLeast &&
        box.x >= 0 &&
        box.x + box.width <= PHONE.width
      );
    })
    .toBe(true);
}

/** Nothing is over the element: a click in its center reaches it. */
async function onTop(page: Page, element: Locator) {
  await expect(element).toBeVisible();
  await element.click({ trial: true });
}

test.describe('@feature:phone Phone', () => {
  test.setTimeout(90_000);

  test('the editors and their panels fit the screen of a phone', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );
    const base = `/orgs/${workspace.org.slug}/projects/${workspace.project.slug}`;

    await test.step('code and run of an API', async () => {
      const editor = new ApiEditorPage(page);
      await editor.openProjectApis(workspace);
      await editor.createBlankApi('Phone');
      await fits(page.locator('#editor-scroll-region'), 300);
      await fits(editor.chatPanel, 300);

      await page.getByRole('link', { name: 'Run', exact: true }).click();
      await fits(editor.requestBuilder, 300);
      await fits(editor.responseViewer, 300);

      // The last tab is reached by scrolling the tabs
      await page.getByRole('link', { name: 'Info', exact: true }).click();
      await expect(page).toHaveURL(/\/edit\/info/);
    });

    await test.step('panel of a table', async () => {
      await page.goto(`${base}/tables`);
      await page.getByRole('link', { name: /^Customers/ }).click();
      await page.getByTestId('table-save').click();
      await page.getByTestId('row-new').click();
      const drawer = page.locator('[data-role="row-drawer"]');
      await fits(drawer, PHONE.width);
      await onTop(page, drawer.getByTitle('Close'));
      await drawer.getByTitle('Close').click();
      await expect(drawer).toBeHidden();
    });

    await test.step('panel of a step of a flow', async () => {
      await startNew(page, `${base}/flows`, 'blank', 'Phone');
      await fits(page.getByRole('button', { name: 'Activate' }), 60);

      // A finger does not drag from the bar: a tap adds the step
      await page.getByTestId('flow-palette-node-start').click();
      await page.getByTestId('flow-palette-node-delay').click();
      await expect(page.locator('.drawflow-node')).toHaveCount(2);
      await page.locator('.drawflow-node').last().click();
      const close = page.locator('aside').getByTitle('Close');
      await fits(close, 20);
      await onTop(page, close);
    });
  });
});
