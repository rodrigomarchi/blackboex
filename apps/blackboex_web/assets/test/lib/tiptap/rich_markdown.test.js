/**
 * @file Verifies local Markdown adapters for rich Tiptap features.
 */
import { afterEach, describe, expect, it, vi } from "vitest";
import { Editor } from "@tiptap/core";
import { buildTiptapExtensions } from "../../../js/lib/tiptap/editor_config";
import {
  isBlockMarkdownPaste,
  requiresHTMLTextBlock,
} from "../../../js/lib/tiptap/rich_markdown";

const richMarkdown = [
  "# Heading One",
  "## Heading Two",
  "### Heading Three",
  "",
  "Paragraph with **bold text**, *italic text*, ~~strike text~~, `inline code`, <u>underlined text</u>, <mark>highlighted text</mark>, <sub>subscript text</sub>, <sup>superscript text</sup>, and [docs link](https://example.com/docs).",
  "",
  '<p style="text-align: center"><span style="color: rgb(220, 38, 38)">Centered red paragraph</span></p>',
  "",
  "- Bullet item one",
  "- Bullet item two",
  "",
  "1. Ordered item one",
  "2. Ordered item two",
  "",
  "- [x] Done task",
  "- [ ] Open task",
  "",
  "> Quoted block",
  "",
  "---",
  "",
  "```javascript",
  "const answer = 42;",
  "```",
  "",
  "| Name | Value |",
  "| --- | --- |",
  "| Alpha | One |",
  "",
  "![Tiptap test image](https://example.com/tiptap-e2e.png)",
  "",
  "```mermaid",
  "graph TD",
  "  A[Start] --> B[Done]",
  "```",
].join("\n");

function buildEditor(content) {
  const element = document.createElement("div");
  document.body.appendChild(element);

  return new Editor({
    element,
    extensions: buildTiptapExtensions({
      bubbleMenuEl: document.createElement("div"),
      placeholder: "Write",
    }),
    content,
  });
}

describe("rich markdown adapters", () => {
  afterEach(() => {
    document.body.innerHTML = "";
  });

  it("detects block Markdown pastes", () => {
    expect(isBlockMarkdownPaste("inline **markdown**")).toBe(false);
    expect(isBlockMarkdownPaste("# Heading")).toBe(true);
    expect(isBlockMarkdownPaste("- [x] Done")).toBe(true);
    expect(isBlockMarkdownPaste("| A | B |\n| --- | --- |")).toBe(true);
    expect(isBlockMarkdownPaste("```mermaid\ngraph TD\n```")).toBe(true);
    expect(isBlockMarkdownPaste('<p style="text-align: center">Text</p>')).toBe(
      true,
    );
  });

  it("serializes aligned and colored paragraphs as HTML", () => {
    const editor = buildEditor(
      '<p style="text-align: center"><span style="color: rgb(220, 38, 38)">Centered red paragraph</span></p>',
    );

    const markdown = editor.storage.markdown.getMarkdown();
    expect(markdown).toContain('<p style="text-align: center;');
    expect(markdown).toContain('<span style="color: rgb(220, 38, 38);');
    expect(markdown).toContain("Centered red paragraph");

    editor.destroy();
  });

  it("keeps plain paragraphs in Markdown mode", () => {
    expect(requiresHTMLTextBlock({ attrs: { textAlign: null } })).toBe(false);
    expect(requiresHTMLTextBlock({ attrs: { textAlign: "center" } })).toBe(
      true,
    );

    const editor = buildEditor("Plain paragraph");

    expect(editor.storage.markdown.getMarkdown()).toBe("Plain paragraph");

    editor.destroy();
  });

  it("parses Mermaid fences as mermaid code blocks", () => {
    const editor = buildEditor("```mermaid\ngraph TD\n  A --> B\n```");
    const codeBlock = editor.state.doc.firstChild;

    expect(codeBlock.type.name).toBe("codeBlock");
    expect(codeBlock.attrs.language).toBe("mermaid");
    expect(codeBlock.textContent).toContain("graph TD");
    expect(editor.storage.markdown.getMarkdown()).toContain("```mermaid");

    editor.destroy();
  });

  it("parses Mermaid fences inside a larger Markdown document", () => {
    const editor = buildEditor(richMarkdown);
    const codeBlocks = [];

    editor.state.doc.descendants((node) => {
      if (node.type.name === "codeBlock") {
        codeBlocks.push(node);
      }
    });

    expect(codeBlocks.map((node) => node.attrs.language)).toEqual([
      "javascript",
      "mermaid",
    ]);
    expect(codeBlocks[1].textContent).toContain("graph TD");

    editor.destroy();
  });

  it("clipboard parser preserves Mermaid fences in block pastes", () => {
    const editor = buildEditor("Initial body");
    const plugin = editor.state.plugins.find((candidate) =>
      candidate.key.startsWith("richMarkdownClipboard"),
    );
    const slice = plugin.props.clipboardTextParser(
      richMarkdown,
      editor.state.selection.$from,
      false,
    );
    const codeBlocks = [];

    slice.content.descendants((node) => {
      if (node.type.name === "codeBlock") {
        codeBlocks.push(node);
      }
    });

    expect(codeBlocks.map((node) => node.attrs.language)).toEqual([
      "javascript",
      "mermaid",
    ]);
    expect(codeBlocks[1].textContent).toContain("graph TD");

    editor.destroy();
  });

  it("handlePaste applies block Markdown directly to the document", () => {
    const editor = buildEditor("Initial body");
    const plugin = editor.state.plugins.find((candidate) =>
      candidate.key.startsWith("richMarkdownClipboard"),
    );
    const event = {
      clipboardData: { getData: () => richMarkdown },
      preventDefault: vi.fn(),
      shiftKey: false,
    };
    let dispatchedTransaction = null;
    const view = {
      state: editor.state,
      dispatch: (transaction) => {
        dispatchedTransaction = transaction;
      },
    };
    const handled = plugin.props.handlePaste(view, event);
    const codeBlocks = [];

    dispatchedTransaction.doc.descendants((node) => {
      if (node.type.name === "codeBlock") {
        codeBlocks.push(node);
      }
    });

    expect(handled).toBe(true);
    expect(event.preventDefault).toHaveBeenCalledOnce();
    expect(codeBlocks.map((node) => node.attrs.language)).toEqual([
      "javascript",
      "mermaid",
    ]);
    expect(codeBlocks[1].textContent).toContain("graph TD");

    editor.destroy();
  });
});
