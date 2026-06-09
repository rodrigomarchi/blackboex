/**
 * @file Local Markdown adapters for Tiptap features that are exposed in the UI
 * but are not representable in plain Markdown.
 */
import { getHTMLFromFragment } from "@tiptap/core";
import { Fragment, DOMParser } from "@tiptap/pm/model";
import { Plugin, PluginKey } from "@tiptap/pm/state";
import Heading from "@tiptap/extension-heading";
import Paragraph from "@tiptap/extension-paragraph";
import { defaultMarkdownSerializer } from "prosemirror-markdown";
import { Extension } from "@tiptap/core";

/**
 * Serializes a block node as HTML so non-Markdown attributes survive reloads.
 * @param {import("@tiptap/pm/model").Node} node - ProseMirror node.
 * @returns {string} HTML for the node.
 */
export function nodeToHTML(node) {
  return getHTMLFromFragment(Fragment.from(node), node.type.schema);
}

/**
 * Writes an HTML block into the Markdown serializer output.
 * @param {import("prosemirror-markdown").MarkdownSerializerState} state - Serializer state.
 * @param {import("@tiptap/pm/model").Node} node - ProseMirror node.
 * @returns {void}
 */
function writeHTMLBlock(state, node) {
  state.write(nodeToHTML(node));
  state.closeBlock(node);
}

/**
 * Returns true when a text block carries rich attributes that plain Markdown
 * cannot represent.
 * @param {import("@tiptap/pm/model").Node} node - ProseMirror node.
 * @returns {boolean} True when HTML serialization is required.
 */
export function requiresHTMLTextBlock(node) {
  return Boolean(node.attrs?.textAlign);
}

/**
 * Paragraph extension with Markdown serialization that preserves textAlign.
 */
export const RichMarkdownParagraph = Paragraph.extend({
  addStorage() {
    return {
      markdown: {
        serialize(state, node, parent, index) {
          if (requiresHTMLTextBlock(node)) {
            writeHTMLBlock(state, node);
            return;
          }

          defaultMarkdownSerializer.nodes.paragraph(state, node, parent, index);
        },
        parse: {
          // handled by markdown-it and Tiptap HTML parsing
        },
      },
    };
  },
});

/**
 * Heading extension with Markdown serialization that preserves textAlign.
 */
export const RichMarkdownHeading = Heading.extend({
  addStorage() {
    return {
      markdown: {
        serialize(state, node, parent, index) {
          if (requiresHTMLTextBlock(node)) {
            writeHTMLBlock(state, node);
            return;
          }

          defaultMarkdownSerializer.nodes.heading(state, node, parent, index);
        },
        parse: {
          // handled by markdown-it and Tiptap HTML parsing
        },
      },
    };
  },
});

/**
 * Detects whether pasted Markdown should be parsed as block content instead of
 * inline content. Block parsing is required for fences, tables, lists, headings,
 * quotes, horizontal rules, images, and block HTML.
 * @param {string} text - Clipboard text.
 * @returns {boolean} True when the paste contains block Markdown.
 */
export function isBlockMarkdownPaste(text) {
  return [
    /^```[\s\S]*```$/m,
    /^~~~[\s\S]*~~~$/m,
    /^#{1,6}\s+\S/m,
    /^\s*[-*+]\s+\S/m,
    /^\s*\d+\.\s+\S/m,
    /^\s*[-*+]\s+\[[ xX]\]\s+\S/m,
    /^>\s+\S/m,
    /^\s*---+\s*$/m,
    /^\s*\|.+\|\s*$/m,
    /^!\[[^\]]*]\([^)]+\)/m,
    /^<(p|h[1-6]|ul|ol|li|table|blockquote|pre|hr|img)\b/im,
  ].some((pattern) => pattern.test(text));
}

/**
 * Creates a detached element from HTML for ProseMirror DOM parsing.
 * @param {string} html - HTML string.
 * @returns {HTMLElement} Wrapper element.
 */
function elementFromHTML(html) {
  const element = document.createElement("div");
  element.innerHTML = html;
  return element;
}

/**
 * Clipboard parser that preserves block Markdown structure when users paste a
 * complete rich document into the editor.
 */
export const RichMarkdownClipboard = Extension.create({
  name: "richMarkdownClipboard",
  priority: 1000,

  addOptions() {
    return {
      transformPastedText: false,
      transformCopiedText: false,
    };
  },

  addProseMirrorPlugins() {
    return [
      new Plugin({
        key: new PluginKey("richMarkdownClipboard"),
        props: {
          handlePaste: (view, event) => {
            const text = event.clipboardData?.getData("text/plain");

            if (
              !text ||
              !this.options.transformPastedText ||
              event.shiftKey ||
              !isBlockMarkdownPaste(text)
            ) {
              return false;
            }

            event.preventDefault();

            const parsed = this.editor.storage.markdown.parser.parse(text, {
              inline: false,
            });
            const slice = DOMParser.fromSchema(this.editor.schema).parseSlice(
              elementFromHTML(parsed),
              { preserveWhitespace: true },
            );

            view.dispatch(
              view.state.tr.replaceSelection(slice).scrollIntoView(),
            );

            return true;
          },

          clipboardTextParser: (text, context, plainText) => {
            if (plainText || !this.options.transformPastedText) {
              return null;
            }

            const isBlockPaste = isBlockMarkdownPaste(text);
            const parsed = this.editor.storage.markdown.parser.parse(text, {
              inline: !isBlockPaste,
            });
            const parseOptions = {
              preserveWhitespace: true,
              ...(isBlockPaste ? {} : { context }),
            };

            return DOMParser.fromSchema(this.editor.schema).parseSlice(
              elementFromHTML(parsed),
              parseOptions,
            );
          },

          clipboardTextSerializer: (slice) => {
            if (!this.options.transformCopiedText) {
              return null;
            }

            return this.editor.storage.markdown.serializer.serialize(
              slice.content,
            );
          },
        },
      }),
    ];
  },
});
