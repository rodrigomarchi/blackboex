/**
 * @file Pure helpers for the generic CodeMirror LiveView hook.
 */
/**
 * Parses `data-*` attributes from the CodeEditor hook root.
 * @param {HTMLElement} el - Hook root carrying editor configuration in dataset fields.
 * @returns {{language: string, readOnly: boolean, minimal: boolean, eventName: string | undefined, fieldName: string | undefined, saveEvent: string | undefined, initialValue: string}} CodeMirror hook options.
 */
export function buildCodeEditorOptions(el) {
  return {
    language: el.dataset.language || "text",
    readOnly: el.dataset.readonly === "true",
    minimal: el.dataset.minimal === "true",
    eventName: el.dataset.event,
    fieldName: el.dataset.field,
    saveEvent: el.dataset.saveEvent,
    initialValue: el.dataset.value || "",
  };
}

/**
 * Builds the Mod+S shortcut: sends the text, and then `data-save-event`.
 * @param {{pushEvent: (event: string, payload: object) => void}} hook - LiveView hook instance.
 * @param {((view: object) => void) | undefined} send - Sends the text.
 * @param {string | undefined} saveEvent - LiveView event that saves.
 * @returns {Array<object>} CodeMirror key bindings.
 */
export function buildSaveKeys(hook, send, saveEvent) {
  if (!send || !saveEvent) return [];

  const run = (view) => {
    send(view);
    hook.pushEvent(saveEvent, {});
    return true;
  };
  return [{ key: "Mod-s", run }];
}

const PENDING = "blackboex:pending-text";
const TYPING_PAUSE = 300;

/**
 * Hears when an editor inside `el` has text that the server does not have yet.
 * @param {HTMLElement} el - An element around the editors.
 * @returns {() => boolean} Tells if there is such a text now.
 */
export function watchPendingText(el) {
  let pending = false;
  el.addEventListener(PENDING, (event) => {
    pending = event.detail;
  });
  return () => pending;
}

/**
 * Sends the text of an editor to LiveView, and tells what comes back from it apart from a text that
 * the server changed: what comes back late must not replace what the person typed after it.
 * @param {object} hook - LiveView hook instance.
 * @param {{eventName: string, fieldName?: string, initialValue: string}} options - What to send.
 * @returns {{typed: (view: object) => void, send: (view: object) => void, incoming: (value: string) => string | undefined, stop: () => void}}
 *   `typed` sends after a pause, `send` sends now, and `incoming` gives the text to show, if any.
 */
export function buildTextSync(hook, { eventName, fieldName, initialValue }) {
  const sent = new Set();
  let seen = initialValue;
  let last = null;
  let timer = null;

  const pending = (detail) =>
    hook.el.dispatchEvent(new CustomEvent(PENDING, { bubbles: true, detail }));

  const send = (view) => {
    clearTimeout(timer);
    timer = null;
    const value = view.state.doc.toString();
    last = value;
    sent.add(value);
    const payload = fieldName ? { field: fieldName, value } : { value };
    hook.pushEvent(eventName, payload, () => {
      if (!timer && last === value) pending(false);
    });
  };

  return {
    send,
    typed(view) {
      pending(true);
      clearTimeout(timer);
      timer = setTimeout(() => send(view), TYPING_PAUSE);
    },
    incoming(value) {
      if (value === undefined || value === seen) return undefined;
      seen = value;
      const mine = sent.has(value);
      if (!mine || value === last) sent.clear();
      return mine ? undefined : value;
    },
    stop() {
      clearTimeout(timer);
      pending(false);
    },
  };
}

/**
 * Decides whether an external LiveView value should replace editor content.
 * @param {string | undefined} newValue - Incoming value from `data-value`.
 * @param {string} currentValue - Current CodeMirror document text.
 * @returns {boolean} True when the incoming value is defined and different.
 */
export function shouldSyncDocument(newValue, currentValue) {
  return newValue !== undefined && newValue !== currentValue;
}

/**
 * Replaces the full CodeMirror document when LiveView sends changed content.
 * @param {{state: {doc: {toString: () => string, length: number}}, dispatch: Function} | null} view - CodeMirror EditorView or test double.
 * @param {string | undefined} newValue - Incoming document text.
 * @returns {boolean} True when a CodeMirror transaction was dispatched.
 */
export function syncCodeMirrorDocument(view, newValue) {
  if (!view) return false;
  const currentValue = view.state.doc.toString();
  if (!shouldSyncDocument(newValue, currentValue)) return false;

  view.dispatch({
    changes: { from: 0, to: view.state.doc.length, insert: newValue },
  });
  return true;
}
