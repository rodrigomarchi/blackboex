/**
 * @file Verifies CodeMirror extension assembly for editor hook variants.
 *
 * Covers the full editor setup with language support and the intentionally
 * smaller minimal read-only configuration used for compact embedded previews.
 */
import { EditorView } from "@codemirror/view";
import { describe, expect, it } from "vitest";
import { undo } from "@codemirror/commands";
import { EditorState } from "@codemirror/state";
import { buildExtensions, jsonProblems } from "../../js/lib/codemirror_setup";

describe("codemirror setup", () => {
  it("builds full editor extensions with language support", () => {
    const extensions = buildExtensions({
      language: "json",
      readOnly: false,
      minimal: false,
      onBlur: null,
    });

    expect(extensions.length).toBeGreaterThan(8);
  });

  it("keeps minimal read-only editors smaller", () => {
    const full = buildExtensions({
      language: "json",
      readOnly: true,
      minimal: false,
      onBlur: null,
    });
    const minimal = buildExtensions({
      language: "json",
      readOnly: true,
      minimal: true,
      onBlur: null,
    });

    expect(minimal.length).toBeLessThan(full.length);
  });

  it("wraps long lines of data and text, and keeps the lines of code", () => {
    const wraps = (language) =>
      buildExtensions({ language, readOnly: true, minimal: true }).includes(
        EditorView.lineWrapping,
      );

    expect(wraps("json")).toBe(true);
    expect(wraps("text")).toBe(true);
    expect(wraps("elixir")).toBe(false);
  });

  it("accepts the values of a flow in JSON, and finds what is wrong around them", () => {
    const problems = (doc) =>
      jsonProblems({ state: EditorState.create({ doc }) });

    expect(problems("")).toEqual([]);
    expect(problems("Hi {{input.name}}")).toEqual([]);
    expect(problems('{"a": {{input.a}}, "b": "{{input.b}}"}')).toEqual([]);
    expect(problems('{"a": {{input.a}}, "b"}')).toHaveLength(1);
  });

  it("undoes what the person wrote", () => {
    const extensions = buildExtensions({ language: "elixir", minimal: true });
    const view = new EditorView({
      state: EditorState.create({ doc: "one", extensions }),
    });

    view.dispatch({ changes: { from: 3, insert: " two" } });
    expect(undo(view)).toBe(true);
    expect(view.state.doc.toString()).toBe("one");
    view.destroy();
  });
});
