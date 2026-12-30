/**
 * @file Verifies the field of a public chat: what sends, what stays, and the
 * conversation that the tab keeps.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import ChatComposer from "../../../js/hooks/global/chat_composer_hook";
import {
  cleanupDOM,
  getPushEvents,
  mountHook,
  simulateEvent,
} from "../../helpers/hook_helper";

const mount = () =>
  mountHook(ChatComposer, {
    tag: "form",
    html: '<textarea name="message"></textarea><button type="submit"></button>',
    attrs: { "data-key": "abc" },
  });

const press = (field, options = {}) => {
  const event = new KeyboardEvent("keydown", {
    key: "Enter",
    cancelable: true,
    ...options,
  });
  field.dispatchEvent(event);
  return event;
};

describe("ChatComposer hook", () => {
  beforeEach(() => sessionStorage.clear());
  afterEach(() => cleanupDOM());

  it("sends with Enter, and only when there is something to send", () => {
    const hook = mount();
    hook.el.requestSubmit = vi.fn();
    press(hook.field);
    expect(hook.el.requestSubmit).not.toHaveBeenCalled();

    hook.field.value = "Hello";
    expect(press(hook.field, { shiftKey: true }).defaultPrevented).toBe(false);
    expect(hook.el.requestSubmit).not.toHaveBeenCalled();

    hook.el.querySelector("button").disabled = true;
    expect(press(hook.field).defaultPrevented).toBe(true);
    expect(hook.el.requestSubmit).not.toHaveBeenCalled();

    hook.el.querySelector("button").disabled = false;
    press(hook.field);
    expect(hook.el.requestSubmit).toHaveBeenCalledOnce();
  });

  it("sends only files too", () => {
    const hook = mount();
    hook.el.requestSubmit = vi.fn();
    hook.el.insertAdjacentHTML("beforeend", '<li data-role="chosen-file">');
    press(hook.field);
    expect(hook.el.requestSubmit).toHaveBeenCalledOnce();
  });

  it("clears the field only after the server accepts the message", () => {
    const hook = mount();
    hook.field.value = "Hello";
    hook.field.dispatchEvent(new Event("input"));
    expect(hook.field.value).toBe("Hello");

    simulateEvent(hook, "chat:conversation", { id: "1" });
    expect(hook.field.value).toBe("");
    expect(sessionStorage.getItem("chat:abc")).toBe("1");
  });

  it("goes on with the conversation after a reload or a reconnection", () => {
    expect(getPushEvents(mount(), "resume")).toEqual([]);
    sessionStorage.setItem("chat:abc", "1");

    const hook = mount();
    hook.reconnected();
    expect(getPushEvents(hook, "resume")).toEqual([{ id: "1" }, { id: "1" }]);

    simulateEvent(hook, "chat:conversation", { id: null });
    expect(sessionStorage.getItem("chat:abc")).toBeNull();
  });
});
