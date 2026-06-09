import { test, expect } from '@playwright/test';
import { richMarkdown } from '../../helpers/pageContent';
import { seedWorkspace } from '../../helpers/workspace';
import { LoginPage } from '../../pages/LoginPage';
import { PageEditorPage } from '../../pages/PageEditorPage';

test.describe('@feature:pages Pages Tiptap editor', () => {
  test('pastes, saves, reloads, and renders the supported block matrix', async ({
    page,
  }) => {
    const workspace = seedWorkspace({
      pages: [{ title: 'Tiptap Matrix', content: 'Initial body' }],
    });
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new PageEditorPage(page);
    await editor.openPage(workspace, workspace.pages[0].slug);
    await editor.pasteMarkdownContent(richMarkdown, 'Heading One');

    await page.reload();
    await editor.waitForEditor();

    await expect(editor.editor.locator('h1')).toContainText('Heading One');
    await expect(editor.editor.locator('h2')).toContainText('Heading Two');
    await expect(editor.editor.locator('h3')).toContainText('Heading Three');
    await expect(editor.editor.locator('strong')).toContainText('bold text');
    await expect(editor.editor.locator('em')).toContainText('italic text');
    await expect(editor.editor.locator('s')).toContainText('strike text');
    await expect(editor.editor.locator('p code')).toContainText('inline code');
    await expect(editor.editor.locator('u')).toContainText('underlined text');
    await expect(editor.editor.locator('mark')).toContainText('highlighted text');
    await expect(editor.editor.locator('sub')).toContainText('subscript text');
    await expect(editor.editor.locator('sup')).toContainText('superscript text');
    await expect(
      editor.editor.locator('a[href="https://example.com/docs"]'),
    ).toContainText('docs link');
    await expect(
      editor.editor.locator('p[style*="text-align: center"]'),
    ).toContainText('Centered red paragraph');
    await expect(
      editor.editor.locator('span[style*="color"]').filter({
        hasText: 'Centered red paragraph',
      }),
    ).toBeVisible();
    await expect(
      editor.editor.locator('ul:not([data-type="taskList"])'),
    ).toContainText('Bullet item one');
    await expect(editor.editor.locator('ol')).toContainText('Ordered item one');
    await expect(
      editor.editor.locator('ul[data-type="taskList"] li[data-checked="true"]'),
    ).toContainText('Done task');
    await expect(
      editor.editor.locator('ul[data-type="taskList"] li[data-checked="false"]'),
    ).toContainText('Open task');
    await expect(editor.editor.locator('blockquote')).toContainText(
      'Quoted block',
    );
    await expect(editor.editor.locator('hr')).toHaveCount(1);

    const javascriptBlock = editor.tiptapRoot
      .locator('.tiptap-code-block-wrapper')
      .filter({ hasText: 'const answer = 42;' });
    await expect(javascriptBlock.locator('.tiptap-cb-lang-select')).toHaveValue(
      'javascript',
    );
    await expect(javascriptBlock.locator('code')).toContainText(
      'const answer = 42;',
    );

    await expect(editor.editor.locator('table')).toBeVisible();
    await expect(editor.editor.locator('th')).toContainText(['Name', 'Value']);
    await expect(editor.editor.locator('td')).toContainText(['Alpha', 'One']);
    await expect(
      editor.editor.locator('img[alt="Tiptap test image"]'),
    ).toHaveAttribute('src', 'https://example.com/tiptap-e2e.png');
  });
});
