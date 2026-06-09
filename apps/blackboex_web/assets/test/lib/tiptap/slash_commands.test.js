/**
 * @file Verifies Tiptap slash command catalog filtering and menu behavior.
 *
 * Covers returning the full command catalog, filtering by title, description, or
 * category, creating the floating menu, keyboard navigation, command selection,
 * and cleanup on Escape.
 */
import { describe, expect, it } from "vitest";
import {
  COMMANDS,
  createSlashSuggestion,
} from "../../../js/lib/tiptap/slash_commands";
import "../../helpers/hook_helper";

describe("slash commands", () => {
  it("returns the full catalog for an empty query", () => {
    const suggestion = createSlashSuggestion();

    expect(suggestion.items({ query: "" })).toBe(COMMANDS);
  });

  it("filters by title, description, and category", () => {
    const suggestion = createSlashSuggestion();

    expect(
      suggestion.items({ query: "table" }).map((cmd) => cmd.title),
    ).toContain("Table");
    expect(
      suggestion.items({ query: "diagram" }).map((cmd) => cmd.title),
    ).toContain("Mermaid Diagram");
    expect(
      suggestion.items({ query: "alignment" }).map((cmd) => cmd.title),
    ).toContain("Align Left");
  });

  it("handles menu keyboard navigation", () => {
    const suggestion = createSlashSuggestion();
    const renderer = suggestion.render();
    const editor = {
      view: { coordsAtPos: () => ({ left: 10, bottom: 20 }) },
      chain: () => ({
        focus: () => ({
          deleteRange: () => ({ setParagraph: () => ({ run: () => true }) }),
        }),
      }),
    };

    renderer.onStart({
      editor,
      range: { from: 1, to: 2 },
      items: suggestion.items({ query: "text" }),
    });

    expect(document.querySelector(".slash-command-menu")).not.toBeNull();
    expect(
      renderer.onKeyDown({
        event: new KeyboardEvent("keydown", { key: "ArrowDown" }),
      }),
    ).toBe(true);
    expect(
      renderer.onKeyDown({
        event: new KeyboardEvent("keydown", { key: "Escape" }),
      }),
    ).toBe(true);
    expect(document.querySelector(".slash-command-menu")).toBeNull();
  });

  it("inserts Mermaid as a structured code block", () => {
    const inserted = [];
    const chain = {
      focus: () => chain,
      deleteRange: () => chain,
      insertContent: (content) => {
        inserted.push(content);
        return chain;
      },
      run: () => true,
    };
    const mermaid = COMMANDS.find(
      (command) => command.title === "Mermaid Diagram",
    );

    expect(
      mermaid.command({
        editor: { chain: () => chain },
        range: { from: 1, to: 2 },
      }),
    ).toBe(true);
    expect(inserted).toEqual([
      {
        type: "codeBlock",
        attrs: { language: "mermaid" },
        content: [
          {
            type: "text",
            text: "graph TD\n  A[Start] --> B{Decision}\n  B -- Yes --> C[Done]\n  B -- No --> A",
          },
        ],
      },
    ]);
  });
});
