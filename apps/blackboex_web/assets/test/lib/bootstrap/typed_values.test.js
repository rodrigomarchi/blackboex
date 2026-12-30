/**
 * @file Verifies that the first connected render keeps what a person typed.
 *
 * Covers text, checkbox and select fields before the connection, and that the
 * server decides the values after it.
 */
import { describe, expect, it } from "vitest";
import { keepTypedValue } from "../../../js/lib/bootstrap/typed_values";

/**
 * Builds the element on the page, inside its view, and the rendered one.
 * @param {string} html - HTML of the field.
 * @param {string} [state=""] - Class of the view.
 * @returns {{from: HTMLElement, to: HTMLElement}} Both elements.
 */
function pair(html, state = "") {
  document.body.innerHTML = `<div class="${state}">${html}</div><div>${html}</div>`;
  const [view, next] = document.body.children;
  return { from: view.firstElementChild, to: next.firstElementChild };
}

describe("keepTypedValue", () => {
  it("keeps the text that was typed before the connection", () => {
    for (const html of ['<input value="a">', "<textarea>a</textarea>"]) {
      const { from, to } = pair(html);
      from.value = "typed";
      keepTypedValue(from, to);
      expect(to.value).toBe("typed");
    }
  });

  it("keeps a checkbox and an option", () => {
    const box = pair('<input type="checkbox" checked>');
    box.from.checked = false;
    keepTypedValue(box.from, box.to);
    expect(box.to.checked).toBe(false);

    const select = pair(
      "<select><option selected>a</option><option>b</option></select>",
    );
    select.from.value = "b";
    keepTypedValue(select.from, select.to);
    expect(select.to.value).toBe("b");
    expect(select.to.options[0].hasAttribute("selected")).toBe(false);
  });

  it("takes the value of the server when nobody typed", () => {
    const { from, to } = pair('<input value="a">');
    to.value = "from the server";
    keepTypedValue(from, to);
    expect(to.value).toBe("from the server");
  });

  it("lets the server decide after the connection", () => {
    const { from, to } = pair('<input value="a">', "phx-connected");
    from.value = "typed";
    keepTypedValue(from, to);
    expect(to.value).toBe("a");
  });
});
