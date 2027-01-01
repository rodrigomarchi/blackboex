/**
 * @file Verifies CodeMirror extension assembly for editor hook variants.
 *
 * Covers the full editor setup with language support and the intentionally
 * smaller minimal read-only configuration used for compact embedded previews.
 */
import { EditorView } from "@codemirror/view";
import { describe, expect, it } from "vitest";
import { buildExtensions } from "../../js/lib/codemirror_setup";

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
});
