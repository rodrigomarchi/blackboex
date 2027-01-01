/**
 * @file Maps browser keyboard events to the events of the tab of the API editor that is open.
 */
/**
 * Finds the LiveView event of a shortcut: Mod+S saves and Mod+Enter sends. A tab that does
 * neither has no event for it, and the browser keeps its own shortcut.
 * @param {KeyboardEvent} event - Browser keydown event.
 * @param {{save?: string, send?: string}} events - Names of the events of the tab.
 * @returns {string | null} LiveView event name or null.
 */
export function shortcutEvent(event, { save, send }) {
  if (event.defaultPrevented || !(event.metaKey || event.ctrlKey)) return null;
  if (event.key === "s") return save || null;
  if (event.key === "Enter") return send || null;
  return null;
}
