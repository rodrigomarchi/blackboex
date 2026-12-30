/**
 * @file Verifies Phoenix LiveSocket construction shared by browser entrypoints.
 *
 * Covers CSRF token lookup from meta tags and the default `/live` path, Socket
 * class, long-poll fallback, params, and hook map passed to `new LiveSocket`.
 */
import { describe, expect, it } from "vitest";
import {
  buildLiveSocket,
  csrfToken,
  livePath,
} from "../../../js/lib/bootstrap/live_socket";
import { keepTypedValue } from "../../../js/lib/bootstrap/typed_values";

describe("live_socket", () => {
  it("reads the CSRF token from meta tags", () => {
    document.head.innerHTML = '<meta name="csrf-token" content="token-1">';

    expect(csrfToken()).toBe("token-1");
  });

  it("reads the path of the socket from the page", () => {
    document.head.innerHTML = '<meta name="live-path" content="/embed/live">';
    expect(livePath()).toBe("/embed/live");
  });

  it("constructs LiveSocket with default Phoenix params and hook map", () => {
    document.head.innerHTML = '<meta name="csrf-token" content="token-2">';
    const hooks = { HookA: {} };
    let captured = null;
    class FakeLiveSocket {
      constructor(path, socket, opts) {
        captured = { path, socket, opts };
      }
    }
    class FakeSocket {}

    const instance = buildLiveSocket(FakeLiveSocket, FakeSocket, hooks);

    expect(instance).toBeInstanceOf(FakeLiveSocket);
    expect(captured.path).toBe("/live");
    expect(captured.socket).toBe(FakeSocket);
    expect(captured.opts.longPollFallbackMs).toBe(2500);
    expect(captured.opts.params).toEqual({
      _csrf_token: "token-2",
      timezone: Intl.DateTimeFormat().resolvedOptions().timeZone,
    });
    expect(captured.opts.hooks).toBe(hooks);
    expect(captured.opts.dom.onBeforeElUpdated).toBe(keepTypedValue);
  });
});
