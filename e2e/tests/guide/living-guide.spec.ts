import { test, expect } from '@playwright/test';
import { shot } from '../../helpers/shots';
import { seedWorkspace } from '../../helpers/workspace';
import { PlaygroundEditorPage } from '../../pages/PlaygroundEditorPage';
import { LoginPage } from '../../pages/LoginPage';

test.describe('@feature:guide Guide', () => {
  test('explains the product with links that work and examples that are alive', async ({
    page,
  }) => {
    test.setTimeout(180_000);
    await page.setViewportSize({ width: 1440, height: 1000 });
    const { email, password, org } = seedWorkspace({ samples: true });
    await new LoginPage(page).loginWithPassword(email, password);

    await page.goto(`/orgs/${org.slug}/guide`);
    const guide = page.locator('#guide');
    await expect(
      guide.getByRole('heading', { name: 'Welcome to Blackboex' }),
    ).toBeVisible();
    await expect(guide.locator('.document-diagram svg')).toBeVisible();
    await shot(page, 'guide-welcome');

    const base = new URL(page.url()).pathname.replace(/\/pages\/.*/, '');

    // Every page, in the order to read them, with every diagram drawn
    const links = new Set<string>();
    for (;;) {
      for (const href of await guide
        .locator('.document-markdown a[href^="/"]')
        .evaluateAll((all) => all.map((a) => a.getAttribute('href')!)))
        links.add(href);

      await expect(guide.locator('code.language-mermaid')).toHaveCount(0);
      const title = await guide.locator('article h2').first().innerText();
      await shot(page, `guide-${title.toLowerCase().replace(/\W+/g, '-')}`);

      const next = page.getByTestId('guide-next');
      if (!(await next.isVisible())) break;
      await next.click();
      await expect(guide.locator('article h2').first()).not.toHaveText(title);
    }

    // Each link opens what it says: a redirect means that it does not exist
    expect(links.size).toBeGreaterThan(80);
    for (const href of links) {
      const response = await page.request.get(href);
      expect(response.status(), href).toBe(200);
      const landed = new URL(response.url()).pathname;
      if (!/\/pages$/.test(href))
        expect(landed.startsWith(href), href).toBe(true);
    }

    // The examples have something to see
    await page.goto(`${base}/approvals`);
    await expect(page.getByText('Purchase: Two monitors')).toBeVisible({
      timeout: 60_000,
    });
    await shot(page, 'guide-example-approvals');
    for (const screen of ['forms', 'chats', 'tables', 'schedules']) {
      await page.goto(`${base}/${screen}`);
      await expect(page.locator('h1')).toBeVisible();
      await shot(page, `guide-example-${screen}`);
    }

    // The code of a playground starts a flow of its project
    const calls = [...links].find((href) =>
      /playgrounds\/.*calling-a-project-flow/.test(href),
    );
    await page.goto(calls!);
    const playground = new PlaygroundEditorPage(page);
    await playground.runCode();
    await expect(playground.outputPanel).toContainText(
      'Hello from Playground!',
    );

    // From a screen to the page that explains it
    await page.goto(`${base}/tables`);
    await page
      .locator('#app-sidebar-desktop')
      .getByTestId('guide-link')
      .click();
    await expect(
      guide.getByRole('heading', { name: 'Tables', exact: true }),
    ).toBeVisible();
  });
});
