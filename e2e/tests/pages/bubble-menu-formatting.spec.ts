import { test, expect } from '@playwright/test';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';
import { PageEditorPage } from '../../pages/PageEditorPage';

test.describe('@feature:pages Pages Tiptap editor', () => {
  test('bubble menu applies inline marks, links, and paragraph alignment', async ({
    page,
  }) => {
    const workspace = seedWorkspace({
      pages: [{ title: 'Bubble Formatting', content: 'Initial body' }],
    });
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new PageEditorPage(page);
    await editor.openPage(workspace, workspace.pages[0].slug);
    await editor.pasteMarkdownContent(
      [
        'Bold target',
        '',
        'Italic target',
        '',
        'Underline target',
        '',
        'Strike target',
        '',
        'Inline code target',
        '',
        'Highlight target',
        '',
        'Subscript target',
        '',
        'Superscript target',
        '',
        'Link target',
        '',
        'Centered target',
        '',
        'Right target',
      ].join('\n'),
      'Bold target',
    );

    await editor.applyBubbleAction('Bold target', 'bold');
    await editor.applyBubbleAction('Italic target', 'italic');
    await editor.applyBubbleAction('Underline target', 'underline');
    await editor.applyBubbleAction('Strike target', 'strike');
    await editor.applyBubbleAction('Inline code target', 'code');
    await editor.applyBubbleAction('Highlight target', 'highlight');
    await editor.applyBubbleAction('Subscript target', 'subscript');
    await editor.applyBubbleAction('Superscript target', 'superscript');

    page.once('dialog', async (dialog) => {
      await dialog.accept('https://example.com/bubble-link');
    });
    await editor.applyBubbleAction('Link target', 'link');

    await editor.applyBubbleAction('Centered target', 'align-center');
    await editor.applyBubbleAction('Right target', 'align-right');
    await editor.saveContentNow();

    await page.reload();
    await editor.waitForEditor();

    await expect(editor.editor.locator('strong')).toContainText('Bold target');
    await expect(editor.editor.locator('em')).toContainText('Italic target');
    await expect(editor.editor.locator('u')).toContainText('Underline target');
    await expect(editor.editor.locator('s')).toContainText('Strike target');
    await expect(editor.editor.locator('p code')).toContainText(
      'Inline code target',
    );
    await expect(editor.editor.locator('mark')).toContainText(
      'Highlight target',
    );
    await expect(editor.editor.locator('sub')).toContainText('Subscript target');
    await expect(editor.editor.locator('sup')).toContainText(
      'Superscript target',
    );
    await expect(
      editor.editor.locator('a[href="https://example.com/bubble-link"]'),
    ).toContainText('Link target');
    await expect(
      editor.editor.locator('p[style*="text-align: center"]'),
    ).toContainText('Centered target');
    await expect(
      editor.editor.locator('p[style*="text-align: right"]'),
    ).toContainText('Right target');
  });
});
