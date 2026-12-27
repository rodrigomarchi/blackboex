import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { IntegrationsPage } from '../../pages/IntegrationsPage';
import { LoginPage } from '../../pages/LoginPage';
import { PageEditorPage } from '../../pages/PageEditorPage';

test.describe('@feature:integrations LLM Integrations', () => {
  test('keeps masked keys, switches providers and tells the editors if AI is configured', async ({
    page,
  }) => {
    const workspace = seedWorkspace();
    const firstKey = 'sk-ant-e2e-first-secret-1234567890';
    const secondKey = 'sk-ant-e2e-second-secret-9876543210';

    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const pageEditor = new PageEditorPage(page);
    await pageEditor.openProjectPages(workspace);
    const pageSlug = pageEditor.currentPageSlug();
    await expect(page.locator('[data-role="llm-not-configured-banner"]')).toBeVisible();

    const integrations = new IntegrationsPage(page);
    await integrations.open(workspace);
    await integrations.expectNotConfigured();
    await integrations.saveKey(firstKey);

    await page.reload();
    await integrations.expectConfigured(firstKey);

    await integrations.setMaxTokens('2000');
    await page.reload();
    await integrations.expectMaxTokens('2000');

    await pageEditor.openPage(workspace, pageSlug);
    await expect(page.locator('[data-role="llm-not-configured-banner"]')).toHaveCount(0);

    await integrations.open(workspace);
    await integrations.saveKey(secondKey, 'deepseek', 'deepseek-flash');
    await integrations.use('deepseek');
    await expect(page.locator('main')).not.toContainText(firstKey);
    await expect(page.locator('main')).not.toContainText(secondKey);

    await integrations.remove('anthropic');
    await integrations.remove('deepseek');
    await integrations.expectNotConfigured();

    await pageEditor.openPage(workspace, pageSlug);
    await expect(page.locator('[data-role="llm-not-configured-banner"]')).toBeVisible();
  });
});
