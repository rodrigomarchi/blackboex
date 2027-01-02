/**
 * @file Builds reusable CodeMirror extension sets for Blackboex editor fields.
 */
/**
 * @typedef {object} CodeMirrorExtensionOptions
 * @property {string} language
 * @property {boolean} readOnly
 * @property {Function | undefined} onBlur
 * @property {boolean} minimal
 */
import { keymap, EditorView } from "@codemirror/view";
import {
  defaultKeymap,
  history,
  historyKeymap,
  indentWithTab,
} from "@codemirror/commands";
import { closeBrackets } from "@codemirror/autocomplete";
import { bracketMatching, indentOnInput } from "@codemirror/language";
import { json, jsonParseLinter } from "@codemirror/lang-json";
import { markdown } from "@codemirror/lang-markdown";
import { linter } from "@codemirror/lint";
import { elixir } from "codemirror-lang-elixir";
import { EditorState } from "@codemirror/state";
import {
  lineNumbers,
  highlightActiveLineGutter,
  highlightActiveLine,
} from "@codemirror/view";
import { blackboexEditorTheme } from "./codemirror_theme";

/**
 * What is wrong in a JSON text. An empty one, a text that is not JSON and the values of a flow
 * (`{{input.total}}`) are fine.
 * @param {{state: EditorState}} view - The editor.
 * @returns {import("@codemirror/lint").Diagnostic[]} The problems.
 */
export function jsonProblems(view) {
  const text = view.state.doc.toString();
  if (!/^\s*[[{]/.test(text)) return [];

  // A number with the same length keeps the places of the problems
  const doc = text.replace(/\{\{[^{}]*\}\}/g, (value) =>
    "1".repeat(value.length),
  );
  return jsonParseLinter()({ state: EditorState.create({ doc }) });
}

/**
 * Builds the CodeMirror extension list for a requested editor mode.
 *
 * The common baseline includes keymaps, bracket helpers and the app theme.
 * Language extensions, JSON linting, read-only state and compact UI are added
 * based on the hook options.
 *
 * @param {CodeMirrorExtensionOptions} options - Language, read-only and UI options.
 * @returns {Array<object>} CodeMirror extensions in initialization order.
 */
export function buildExtensions({ language, readOnly, onBlur, minimal }) {
  const extensions = [
    bracketMatching(),
    indentOnInput(),
    closeBrackets(),
    history(),
    keymap.of([...defaultKeymap, ...historyKeymap, indentWithTab]),
    blackboexEditorTheme,
  ];

  if (!minimal) {
    extensions.push(lineNumbers());
    extensions.push(highlightActiveLineGutter());
    extensions.push(highlightActiveLine());
  }

  // Code keeps its lines. Data and text have long ones that a person must read whole.
  if (language !== "elixir") extensions.push(EditorView.lineWrapping);

  if (language === "elixir") {
    extensions.push(elixir());
  } else if (language === "json") {
    extensions.push(json());
    extensions.push(linter(jsonProblems));
  } else if (language === "markdown") {
    extensions.push(markdown());
  }

  if (readOnly) {
    extensions.push(EditorState.readOnly.of(true));
    extensions.push(EditorView.editable.of(false));
  }

  if (onBlur) {
    extensions.push(EditorView.domEventHandlers({ blur: onBlur }));
  }

  return extensions;
}
