/**
 * @file Verifies that a tab keeps the answer that a person waits for.
 */
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import FormAnswer from "../../../js/hooks/global/form_answer_hook";
import {
  cleanupDOM,
  getPushEvents,
  mountHook,
  simulateEvent,
} from "../../helpers/hook_helper";

const mount = () =>
  mountHook(FormAnswer, { tag: "main", attrs: { "data-key": "abc" } });

describe("FormAnswer hook", () => {
  beforeEach(() => sessionStorage.clear());
  afterEach(() => cleanupDOM());

  it("asks for the answer after a reload or a reconnection, until another one starts", () => {
    const first = mount();
    expect(getPushEvents(first, "resume")).toEqual([]);
    simulateEvent(first, "form:answer", { id: "1" });

    const hook = mount();
    hook.reconnected();
    expect(getPushEvents(hook, "resume")).toEqual([{ id: "1" }, { id: "1" }]);

    simulateEvent(hook, "form:answer", { id: null });
    expect(getPushEvents(mount(), "resume")).toEqual([]);
  });
});
