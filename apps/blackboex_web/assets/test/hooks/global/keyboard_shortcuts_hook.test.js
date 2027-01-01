/**
 * @file Verifies the KeyboardShortcuts window listener lifecycle.
 *
 * Covers the events of `data-save` and `data-send`, and removing the listener on teardown.
 */
import { mountHook, cleanupDOM } from "../../helpers/hook_helper";
import KeyboardShortcuts from "../../../js/hooks/global/keyboard_shortcuts_hook";

const press = (key) => {
  const event = new KeyboardEvent("keydown", {
    key,
    metaKey: true,
    bubbles: true,
    cancelable: true,
  });
  window.dispatchEvent(event);
  return event;
};

describe("KeyboardShortcuts hook", () => {
  afterEach(() => cleanupDOM());

  it("sends only the events that the tab has", () => {
    const hook = mountHook(KeyboardShortcuts, {
      attrs: { "data-save": "save_code" },
    });

    expect(press("s").defaultPrevented).toBe(true);
    expect(press("Enter").defaultPrevented).toBe(false);
    expect(hook.pushEvent).toHaveBeenCalledOnce();
    expect(hook.pushEvent).toHaveBeenCalledWith("save_code", {});
    hook.destroyed();
  });

  it("removes the window listener on destroy", () => {
    const hook = mountHook(KeyboardShortcuts, {
      attrs: { "data-save": "save_code" },
    });
    hook.destroyed();
    press("s");
    expect(hook.pushEvent).not.toHaveBeenCalled();
  });
});
