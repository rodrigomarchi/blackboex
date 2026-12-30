/**
 * @file Keeps what a person typed while the page was not connected yet.
 *
 * The HTML of a page arrives before its LiveView connects. The first render of
 * the connected page would put the values of the server back in every field,
 * and delete what was typed in between.
 */

/**
 * Tells if a person changed the field after its HTML arrived.
 * @param {HTMLSelectElement} select - Select on the page.
 * @returns {boolean} True when another option was chosen.
 */
function choseAnother(select) {
  const options = [...select.options];
  const initial = options.findLastIndex((option) => option.defaultSelected);
  return select.selectedIndex !== Math.max(initial, 0);
}

/**
 * Copies the values that a person typed to the element that will replace it.
 * @param {HTMLElement} from - Element on the page.
 * @param {HTMLElement} to - What the server rendered for it.
 * @returns {void}
 */
export function keepTypedValue(from, to) {
  if (!from.matches("input, textarea, select")) return;
  if (from.type === "file" || from.closest(".phx-connected")) return;

  if (from.type === "checkbox" || from.type === "radio") {
    if (from.checked !== from.defaultChecked) to.checked = from.checked;
  } else if (from.tagName === "SELECT") {
    if (from.multiple || !choseAnother(from)) return;
    for (const option of to.options)
      option.toggleAttribute("selected", option.value === from.value);
  } else if (from.value !== from.defaultValue) {
    to.value = from.value;
  }
}
