/**
 * @file Verifies the CodeEditor LiveView hook lifecycle.
 *
 * Covers mounting CodeMirror from `data-language`, `data-readonly`,
 * `data-minimal`, and `data-value`, syncing later LiveView dataset patches, and
 * destroying the EditorView on hook teardown.
 */
import { afterEach, describe, expect, it, vi } from "vitest";
import CodeEditor from "../../js/hooks/code_editor";
import { watchPendingText } from "../../js/lib/editor/code_editor";
import { cleanupDOM, mountHook } from "../helpers/hook_helper";

describe("CodeEditor hook", () => {
  afterEach(() => cleanupDOM());

  it("mounts, syncs dataset changes, and destroys CodeMirror", () => {
    const hook = mountHook(CodeEditor, {
      attrs: {
        "data-language": "json",
        "data-readonly": "true",
        "data-minimal": "true",
        "data-value": '{"ok":true}',
      },
    });

    expect(hook.view.state.doc.toString()).toBe('{"ok":true}');

    hook.el.dataset.value = '{"ok":false}';
    hook.updated();

    expect(hook.view.state.doc.toString()).toBe('{"ok":false}');

    hook.destroyed();
    expect(hook.view).toBeNull();
  });

  it("sends what is typed after a pause, and keeps what is typed later", () => {
    vi.useFakeTimers();
    const hook = mountHook(CodeEditor, {
      attrs: {
        "data-value": "1",
        "data-event": "edit_file",
        "data-save-event": "save_code",
      },
    });
    const pending = watchPendingText(hook.el);
    const text = () => hook.view.state.doc.toString();
    const type = (insert) =>
      hook.view.dispatch({ changes: { from: text().length, insert } });
    const receive = (value) => {
      hook.el.dataset.value = value;
      hook.updated();
    };

    type("2");
    expect(pending()).toBe(true);
    expect(hook.__pushEvents).toEqual([]);
    vi.advanceTimersByTime(300);
    expect(hook.__pushEvents).toEqual([
      { event: "edit_file", payload: { value: "12" } },
    ]);

    type("3");
    receive("12");
    expect(text()).toBe("123");
    vi.advanceTimersByTime(300);
    receive("123");

    // Discard: a text of the server replaces it, and is not sent back
    receive("1");
    expect(text()).toBe("1");
    vi.advanceTimersByTime(300);
    expect(hook.__pushEvents).toHaveLength(2);

    hook.destroyed();
    expect(pending()).toBe(false);
    vi.useRealTimers();
  });

  it("sends the text and then saves with the shortcut", () => {
    const hook = mountHook(CodeEditor, {
      attrs: {
        "data-language": "elixir",
        "data-value": "1",
        "data-event": "edit_file",
        "data-field": "/a.ex",
        "data-save-event": "save_code",
      },
    });

    hook.view.contentDOM.dispatchEvent(
      new KeyboardEvent("keydown", {
        key: "s",
        ctrlKey: true,
        bubbles: true,
        cancelable: true,
      }),
    );

    expect(hook.__pushEvents).toEqual([
      { event: "edit_file", payload: { field: "/a.ex", value: "1" } },
      { event: "save_code", payload: {} },
    ]);
    hook.destroyed();
  });
});
