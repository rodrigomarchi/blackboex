/**
 * @file Verifies what happens with the work of a person when they leave a screen.
 *
 * Covers sending the last changes, and the question before changes that are not saved are lost.
 */
import { afterEach, describe, expect, it, vi } from "vitest";
import { beforeLeaving, guardUnsaved } from "../../../js/lib/browser/leaving";

describe("beforeLeaving", () => {
  it("runs on navigation and when the tab closes, until it stops", () => {
    const run = vi.fn();
    const stop = beforeLeaving(run);
    window.dispatchEvent(new Event("phx:page-loading-start"));
    window.dispatchEvent(new Event("pagehide"));
    expect(run).toHaveBeenCalledTimes(2);

    stop();
    window.dispatchEvent(new Event("pagehide"));
    expect(run).toHaveBeenCalledTimes(2);
  });
});

describe("guardUnsaved", () => {
  let stop;
  afterEach(() => {
    stop();
    document.body.innerHTML = "";
  });

  const click = (html) => {
    document.body.innerHTML = html;
    const event = new MouseEvent("click", { bubbles: true, cancelable: true });
    document.querySelector("span").dispatchEvent(event);
    return event.defaultPrevented;
  };

  it("asks before a link leaves, and stays when the person says no", () => {
    const ask = vi.fn(() => false);
    stop = guardUnsaved(() => true, ask);
    expect(click('<a href="/x"><span>x</span></a>')).toBe(true);
    expect(ask).toHaveBeenCalledOnce();
  });

  it("leaves when the person says yes", () => {
    stop = guardUnsaved(
      () => true,
      () => true,
    );
    document.body.addEventListener("click", (e) => e.preventDefault(), {
      once: true,
    });
    const reached = vi.fn();
    document.body.addEventListener("click", reached, { once: true });
    click('<a href="/x"><span>x</span></a>');
    expect(reached).toHaveBeenCalledOnce();
  });

  it("does not ask without changes, or for what stays on the screen", () => {
    const ask = vi.fn(() => false);
    stop = guardUnsaved(() => false, ask);
    click('<a href="#x"><span>x</span></a>');
    stop();

    stop = guardUnsaved(() => true, ask);
    expect(click("<button><span>x</span></button>")).toBe(false);
    expect(click('<a href="#x"><span>x</span></a>')).toBe(false);
    expect(click('<a href="#p" data-phx-link="patch"><span>x</span></a>')).toBe(
      false,
    );
    expect(ask).not.toHaveBeenCalled();
  });

  it("makes the browser ask when the tab closes", () => {
    let unsaved = true;
    stop = guardUnsaved(() => unsaved);
    const close = () => {
      const event = new Event("beforeunload", { cancelable: true });
      window.dispatchEvent(event);
      return event.defaultPrevented;
    };
    expect(close()).toBe(true);
    unsaved = false;
    expect(close()).toBe(false);
  });
});
