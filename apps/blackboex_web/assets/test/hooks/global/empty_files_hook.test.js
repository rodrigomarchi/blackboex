/**
 * @file Verifies the notice about files with nothing inside, which LiveView ignores.
 */
import { afterEach, describe, expect, it } from "vitest";
import EmptyFiles from "../../../js/hooks/global/empty_files_hook";
import { cleanupDOM, mountHook } from "../../helpers/hook_helper";

describe("EmptyFiles hook", () => {
  afterEach(() => cleanupDOM());

  it("names the empty files, until another choice has none", () => {
    const input = document.createElement("input");
    input.id = "phx-1";
    document.body.appendChild(input);
    const el = document.createElement("p");
    el.dataset.upload = "phx-1";
    el.hidden = true;
    el.innerHTML = "<b data-names></b>";
    document.body.appendChild(el);
    const hook = mountHook(EmptyFiles, el);

    const choose = (...files) => {
      Object.defineProperty(input, "files", {
        value: files,
        configurable: true,
      });
      input.dispatchEvent(new Event("input", { bubbles: true }));
    };

    choose(new File([], "a.txt"), new File(["x"], "b.txt"));
    expect(el.hidden).toBe(false);
    expect(el.textContent).toBe("a.txt");

    choose(new File(["x"], "b.txt"));
    expect(el.hidden).toBe(true);
    hook.destroyed();
  });
});
