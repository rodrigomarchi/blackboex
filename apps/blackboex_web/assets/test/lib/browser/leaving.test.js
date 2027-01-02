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

  const settle = () => new Promise((resolve) => setTimeout(resolve));

  it("asks before a link leaves, and stays when the person says no", async () => {
    const ask = vi.fn(async () => false);
    const reached = vi.fn((event) => event.preventDefault());
    stop = guardUnsaved(() => true, ask);
    document.body.addEventListener("click", reached, { once: true });
    expect(click('<a href="/x"><span>x</span></a>')).toBe(true);
    await settle();
    expect(ask).toHaveBeenCalledOnce();
    expect(reached).not.toHaveBeenCalled();
    document.body.removeEventListener("click", reached);
  });

  it("leaves when the person says yes, and the browser does not ask again", async () => {
    const ask = vi.fn(async () => true);
    const reached = vi.fn((event) => event.preventDefault());
    stop = guardUnsaved(() => true, ask);
    document.body.addEventListener("click", reached, { once: true });
    click('<a href="/x"><span>x</span></a>');
    await settle();
    expect(ask).toHaveBeenCalledOnce();
    expect(reached).toHaveBeenCalledOnce();

    const unload = new Event("beforeunload", { cancelable: true });
    window.dispatchEvent(unload);
    expect(unload.defaultPrevented).toBe(false);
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
