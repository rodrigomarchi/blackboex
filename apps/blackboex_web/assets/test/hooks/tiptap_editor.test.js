/**
 * @file Verifies the TiptapEditor LiveView hook factory and lifecycle.
 *
 * Covers dependency injection for tests, bubble menu element creation, extension
 * and editorProps wiring, external Markdown replacement from LiveView dataset
 * updates, and editor destruction.
 */
import { afterEach, describe, expect, it, vi } from "vitest";
import { createTiptapEditorHook } from "../../js/hooks/tiptap_editor";
import { cleanupDOM, mountHook } from "../helpers/hook_helper";

describe("TiptapEditor hook", () => {
  afterEach(() => cleanupDOM());

  it("mounts with injected editor wiring, syncs external markdown, and destroys", () => {
    const destroy = vi.fn();
    const setContent = vi.fn();
    const buildExtensions = vi.fn(() => ["extension"]);
    const buildEditorProps = vi.fn(() => ({ attributes: {} }));
    const buildOnUpdate = vi.fn(() => vi.fn());

    class FakeEditor {
      constructor(options) {
        this.options = options;
        this.storage = { markdown: { getMarkdown: () => "old" } };
        this.commands = { setContent };
        this.destroy = destroy;
        this.on = vi.fn();
      }
    }

    const hookDef = createTiptapEditorHook({
      EditorClass: FakeEditor,
      buildExtensions,
      buildEditorProps,
      buildOnUpdate,
    });

    const hook = mountHook(hookDef, {
      attrs: {
        "data-value": "old",
        "data-event": "update_doc",
        "data-field": "body",
        "data-placeholder": "Write",
      },
    });

    expect(buildExtensions).toHaveBeenCalledWith({
      bubbleMenuEl: expect.any(HTMLElement),
      placeholder: "Write",
    });
    expect(hook.editor.options.extensions).toEqual(["extension"]);
    expect(hook.el.__blackboexTiptapEditor).toBe(hook.editor);

    hook.el.dataset.value = "new";
    hook.updated();

    expect(setContent).toHaveBeenCalledWith("new");

    hook.destroyed();
    expect(destroy).toHaveBeenCalledOnce();
    expect(hook.editor).toBeNull();
    expect(hook.el.__blackboexTiptapEditor).toBeUndefined();
  });

  it("sends the last words when the person leaves before the delay", () => {
    vi.useFakeTimers();
    class FakeEditor {
      constructor(options) {
        this.options = options;
        this.storage = { markdown: { getMarkdown: () => "last words" } };
        this.on = vi.fn();
        this.destroy = vi.fn();
      }
    }
    const hook = mountHook(
      createTiptapEditorHook({
        EditorClass: FakeEditor,
        buildExtensions: () => [],
      }),
      { attrs: { "data-event": "update_doc", "data-field": "body" } },
    );
    const payload = { field: "body", value: "last words" };

    hook.editor.options.onUpdate({ editor: hook.editor });
    hook.editor.options.onBlur();
    expect(hook.pushEvent).toHaveBeenCalledWith("update_doc", payload);

    hook.editor.options.onUpdate({ editor: hook.editor });
    window.dispatchEvent(new Event("phx:page-loading-start"));
    expect(hook.pushEvent).toHaveBeenCalledTimes(2);

    vi.runAllTimers();
    expect(hook.pushEvent).toHaveBeenCalledTimes(2);
    hook.destroyed();
    vi.useRealTimers();
  });
});
