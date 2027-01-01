/**
 * @file Verifies the shortcuts of the API editor.
 *
 * Covers saving and sending, and that a tab without the event leaves the key to the browser.
 */
import { shortcutEvent } from "../../../js/lib/global/keyboard_shortcuts";

const key = (name, opts = { ctrlKey: true }) =>
  new KeyboardEvent("keydown", { key: name, cancelable: true, ...opts });

describe("shortcutEvent", () => {
  const events = { save: "save_code", send: "send_request" };

  it("finds the event of the tab", () => {
    expect(shortcutEvent(key("s"), events)).toBe("save_code");
    expect(shortcutEvent(key("s", { metaKey: true }), events)).toBe(
      "save_code",
    );
    expect(shortcutEvent(key("Enter"), events)).toBe("send_request");
  });

  it("is null for what the tab does not do, and for other keys", () => {
    expect(shortcutEvent(key("s"), { send: "send_request" })).toBeNull();
    expect(shortcutEvent(key("Enter"), { save: "save_code" })).toBeNull();
    expect(shortcutEvent(key("l"), events)).toBeNull();
    expect(shortcutEvent(key("s", {}), events)).toBeNull();
  });

  it("is null when the editor of code already saved", () => {
    const event = key("s");
    event.preventDefault();
    expect(shortcutEvent(event, events)).toBeNull();
  });
});
