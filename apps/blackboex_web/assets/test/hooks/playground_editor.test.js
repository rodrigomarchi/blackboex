/**
 * @file Verifies the PlaygroundEditor LiveView hook lifecycle.
 *
 * Covers mounting the Elixir CodeMirror document from `data-value`, replacing
 * the document from the server-pushed `formatted_code` event, and destroying the
 * EditorView on teardown.
 */
import { afterEach, describe, expect, it } from "vitest";
import PlaygroundEditor from "../../js/hooks/playground_editor";
import { cleanupDOM, mountHook, simulateEvent } from "../helpers/hook_helper";

describe("PlaygroundEditor hook", () => {
  afterEach(() => cleanupDOM());

  it("mounts CodeMirror and handles server-pushed document replacement", () => {
    const hook = mountHook(PlaygroundEditor, {
      attrs: { "data-value": "IO.puts(:old)" },
    });

    expect(hook.view.state.doc.toString()).toBe("IO.puts(:old)");

    simulateEvent(hook, "formatted_code", { code: "IO.puts(:new)" });

    expect(hook.view.state.doc.toString()).toBe("IO.puts(:new)");

    hook.destroyed();
    expect(hook.view).toBeNull();
  });

  it("sends the typed code at once when the editor loses focus", () => {
    const hook = mountHook(PlaygroundEditor, { attrs: { "data-value": "" } });

    hook.view.dispatch({ changes: { from: 0, insert: "1 + 1" } });
    expect(hook.__pushEvents).toEqual([]);

    hook.view.contentDOM.dispatchEvent(new FocusEvent("blur"));
    expect(hook.__pushEvents).toEqual([
      { event: "update_code", payload: { value: "1 + 1" } },
    ]);

    hook.view.contentDOM.dispatchEvent(new FocusEvent("blur"));
    expect(hook.__pushEvents).toHaveLength(1);

    hook.destroyed();
  });
});
