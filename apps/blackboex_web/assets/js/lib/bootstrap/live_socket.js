/**
 * @file Phoenix LiveSocket construction helpers for browser entrypoints.
 */
import { keepTypedValue } from "./typed_values";

/**
 * Reads the Phoenix CSRF token from the document meta tag.
 * @param {Document} [doc=document] - Document to inspect.
 * @returns {string | undefined} CSRF token when present.
 */
export function csrfToken(doc = document) {
  return doc.querySelector("meta[name='csrf-token']")?.getAttribute("content");
}

/**
 * The address of the socket. A page inside another site has its own, without a session.
 * @param {Document} [doc=document] - Document to inspect.
 * @returns {string} Path of the LiveView socket.
 */
export function livePath(doc = document) {
  return (
    doc.querySelector("meta[name='live-path']")?.getAttribute("content") ||
    "/live"
  );
}

/**
 * Constructs a Phoenix LiveSocket with Blackboex defaults.
 * @param {new (path: string, socket: Function, options: object) => object} LiveSocket - Phoenix LiveSocket constructor.
 * @param {Function} Socket - Phoenix Socket constructor.
 * @param {object} hooks - Hook map registered with LiveSocket.
 * @param {{params?: object, document?: Document}} [opts={}] - Testable construction overrides.
 * @returns {object} Configured LiveSocket instance.
 */
export function buildLiveSocket(LiveSocket, Socket, hooks, opts = {}) {
  return new LiveSocket(livePath(opts.document), Socket, {
    longPollFallbackMs: 2500,
    params: opts.params || {
      _csrf_token: csrfToken(opts.document || document),
      timezone: Intl.DateTimeFormat().resolvedOptions().timeZone,
    },
    hooks,
    dom: { onBeforeElUpdated: keepTypedValue },
  });
}
