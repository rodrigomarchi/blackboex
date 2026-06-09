import { test, expect } from '@playwright/test';
import { LoginPage } from '../pages/LoginPage';
import { PageEditorPage } from '../pages/PageEditorPage';
import { seedWorkspace } from '../helpers/workspace';

const richMarkdown = [
  '# Heading One',
  '## Heading Two',
  '### Heading Three',
  '',
  'Paragraph with **bold text**, *italic text*, ~~strike text~~, `inline code`, <u>underlined text</u>, <mark>highlighted text</mark>, <sub>subscript text</sub>, <sup>superscript text</sup>, and [docs link](https://example.com/docs).',
  '',
  '<p style="text-align: center"><span style="color: rgb(220, 38, 38)">Centered red paragraph</span></p>',
  '',
  '- Bullet item one',
  '- Bullet item two',
  '',
  '1. Ordered item one',
  '2. Ordered item two',
  '',
  '- [x] Done task',
  '- [ ] Open task',
  '',
  '> Quoted block',
  '',
  '---',
  '',
  '```javascript',
  'const answer = 42;',
  '```',
  '',
  '| Name | Value |',
  '| --- | --- |',
  '| Alpha | One |',
  '| Beta | Two |',
  '',
  '![Tiptap test image](https://example.com/tiptap-e2e.png)',
].join('\n');

const slashCommands = [
  'Text',
  'Heading 1',
  'Heading 2',
  'Heading 3',
  'Bullet List',
  'Numbered List',
  'Task List',
  'Code Block',
  'Blockquote',
  'Divider',
  'Table',
  'Image',
  'Mermaid Diagram',
  'Highlight',
  'Align Left',
  'Align Center',
  'Align Right',
];

test.describe('Pages Tiptap editor', () => {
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
    await expect(editor.editor.locator('ul:not([data-type="taskList"])')).toContainText(
      'Bullet item one',
    );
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

  test('slash command menu exposes every supported insertion type', async ({
    page,
  }) => {
    const workspace = seedWorkspace({
      pages: [{ title: 'Slash Commands', content: '' }],
    });
    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const editor = new PageEditorPage(page);
    await editor.openPage(workspace, workspace.pages[0].slug);
    await editor.openSlashMenu();

    const menu = page.locator('.slash-command-menu');
    for (const command of slashCommands) {
      await expect(menu).toContainText(command);
    }
  });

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
