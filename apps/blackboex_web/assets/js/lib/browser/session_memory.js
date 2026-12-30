/**
 * @file What a tab remembers until it closes.
 *
 * A browser that blocks the data of sites throws an error on each access, for example in a page
 * inside another site. Then nothing is remembered, and the page still works.
 */

/**
 * Keeps a text, or forgets it when there is none.
 * @param {string} key - Name of the text.
 * @param {string | null} value - The text.
 */
export function remember(key, value) {
  try {
    if (value) sessionStorage.setItem(key, value);
    else sessionStorage.removeItem(key);
  } catch {
    // The browser blocks it
  }
}

/**
 * Reads what `remember` kept.
 * @param {string} key - Name of the text.
 * @returns {string | null} The text, when there is one.
 */
export function recall(key) {
  try {
    return sessionStorage.getItem(key);
  } catch {
    return null;
  }
}
