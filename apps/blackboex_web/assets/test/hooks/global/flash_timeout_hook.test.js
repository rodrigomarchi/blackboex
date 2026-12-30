/**
 * @file Verifies that the FlashTimeout hook closes a notice, and when it waits.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import FlashTimeout, {
  FLASH_TIMEOUT_MS,
} from "../../../js/hooks/global/flash_timeout_hook";
import { cleanupDOM, mountHook } from "../../helpers/hook_helper";

describe("FlashTimeout hook", () => {
  let hook;
  let closed;

  beforeEach(() => {
    vi.useFakeTimers();
    const notice = document.createElement("div");
    document.body.appendChild(notice);
    closed = vi.fn();
    notice.addEventListener("click", closed);
    hook = mountHook(FlashTimeout, notice);
  });

  afterEach(() => {
    vi.useRealTimers();
    cleanupDOM();
  });

  it("closes the notice after its time", () => {
    vi.advanceTimersByTime(FLASH_TIMEOUT_MS - 1);
    expect(closed).not.toHaveBeenCalled();
    vi.advanceTimersByTime(1);
    expect(closed).toHaveBeenCalledOnce();
  });

  it("starts again with a new message", () => {
    vi.advanceTimersByTime(FLASH_TIMEOUT_MS - 1);
    hook.updated();
    vi.advanceTimersByTime(FLASH_TIMEOUT_MS - 1);
    expect(closed).not.toHaveBeenCalled();
  });

  it("waits while somebody reads it", () => {
    hook.el.dispatchEvent(new Event("mouseenter"));
    vi.advanceTimersByTime(FLASH_TIMEOUT_MS * 3);
    expect(closed).not.toHaveBeenCalled();

    hook.el.dispatchEvent(new Event("mouseleave"));
    vi.advanceTimersByTime(FLASH_TIMEOUT_MS);
    expect(closed).toHaveBeenCalledOnce();
  });

  it("does nothing after the notice left", () => {
    hook.destroyed();
    vi.advanceTimersByTime(FLASH_TIMEOUT_MS);
    expect(closed).not.toHaveBeenCalled();
  });
});
