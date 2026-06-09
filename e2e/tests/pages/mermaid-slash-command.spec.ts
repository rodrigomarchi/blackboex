import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';
import { PageEditorPage } from '../../pages/PageEditorPage';

test.describe('@feature:pages Pages Tiptap editor', () => {
  test('slash command inserts, saves, and reloads a Mermaid diagram', async ({
    page,
  }) => {
    const workspace = seedWorkspace({
      pages: [{ title: 'Mermaid Page', content: '' }],
    });
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new PageEditorPage(page);
    await editor.openPage(workspace, workspace.pages[0].slug);
    await editor.runSlashCommand('mermaid', 'Mermaid Diagram');

    const mermaidBlock = editor.tiptapRoot
      .locator('.tiptap-code-block-wrapper.is-mermaid')
      .filter({ hasText: 'graph TD' });
    await expect(mermaidBlock.locator('.tiptap-cb-lang-select')).toHaveValue(
      'mermaid',
    );
    await page.getByPlaceholder('Untitled').click();
    await expect(
      mermaidBlock.locator('.tiptap-mermaid-svg-container svg'),
    ).toBeVisible({ timeout: 10_000 });

    await editor.saveContentNow();
    await page.reload();
    await editor.waitForEditor();

    const reloadedMermaidBlock = editor.tiptapRoot
      .locator('.tiptap-code-block-wrapper.is-mermaid')
      .filter({ hasText: 'graph TD' });
    await expect(
      reloadedMermaidBlock.locator('.tiptap-cb-lang-select'),
    ).toHaveValue('mermaid');
    await page.getByPlaceholder('Untitled').click();
    await expect(
      reloadedMermaidBlock.locator('.tiptap-mermaid-svg-container svg'),
    ).toBeVisible({ timeout: 10_000 });
  });
});
