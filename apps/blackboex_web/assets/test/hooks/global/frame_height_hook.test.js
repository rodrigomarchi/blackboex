/**
 * @file Verifies that the FrameHeight hook says to the other site how tall the page is.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import FrameHeight from "../../../js/hooks/global/frame_height_hook";
import { cleanupDOM, mountHook } from "../../helpers/hook_helper";

describe("FrameHeight hook", () => {
  let changed;
  let disconnect;

  beforeEach(() => {
    disconnect = vi.fn();
    vi.stubGlobal(
      "ResizeObserver",
      class {
        constructor(callback) {
          changed = callback;
        }
        observe() {}
        disconnect() {
          disconnect();
        }
      },
    );
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
    cleanupDOM();
  });

  it("sends the height each time it changes, until it leaves", () => {
    const send = vi
      .spyOn(window.parent, "postMessage")
      .mockImplementation(() => {});
    const page = document.createElement("div");
    document.body.appendChild(page);
    Object.defineProperty(page, "offsetHeight", { value: 640 });
    const hook = mountHook(FrameHeight, page);

    changed();
    expect(send).toHaveBeenCalledWith({ blackboexHeight: 640 }, "*");

    hook.destroyed();
    expect(disconnect).toHaveBeenCalledOnce();
  });
});
