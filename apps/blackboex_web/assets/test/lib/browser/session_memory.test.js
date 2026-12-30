/**
 * @file Verifies what a tab remembers, also when the browser blocks it.
 */
import { afterEach, describe, expect, it, vi } from "vitest";
import { recall, remember } from "../../../js/lib/browser/session_memory";

describe("session memory", () => {
  afterEach(() => vi.unstubAllGlobals());

  it("keeps a text, and forgets it", () => {
    remember("chat", "1");
    expect(recall("chat")).toBe("1");
    remember("chat", null);
    expect(recall("chat")).toBeNull();
  });

  it("remembers nothing when the browser blocks it", () => {
    const blocked = () => {
      throw new Error("SecurityError");
    };
    vi.stubGlobal("sessionStorage", { getItem: blocked, setItem: blocked });
    remember("chat", "1");
    expect(recall("chat")).toBeNull();
  });
});
