/**
 * @file Verifies what embed.js adds to the site of somebody else.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const HOST = "https://blackboex.example";

describe("embed", () => {
  let script;

  beforeEach(() => {
    vi.resetModules();
    document.body.innerHTML = "<main></main>";
    script = document.createElement("script");
    script.type = "text/plain";
    script.src = `${HOST}/assets/js/embed.js`;
    script.dataset.page = "abc";
    document.querySelector("main").append(script);
    vi.spyOn(document, "currentScript", "get").mockReturnValue(script);
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  async function load(page) {
    const response = { ok: page !== null, json: async () => page };
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => response),
    );
    await import("../js/embed.js");
    await new Promise((resolve) => setTimeout(resolve, 0));
  }

  const chat = {
    kind: "chat",
    title: "Help",
    path: "/embed/c/abc",
    color: "red",
  };
  const form = { ...chat, kind: "form", path: "/embed/f/abc" };

  it("opens the chat with a button, and closes it", async () => {
    await load(chat);
    expect(fetch).toHaveBeenCalledWith(`${HOST}/embed/abc`);
    const button = document.querySelector("button");
    expect(button.getAttribute("aria-label")).toBe("Help");
    expect(document.querySelector("iframe")).toBeNull();

    button.click();
    const iframe = document.querySelector("iframe");
    expect(iframe.src).toBe(`${HOST}/embed/c/abc`);
    expect(iframe.style.display).toBe("block");
    expect(button.getAttribute("aria-expanded")).toBe("true");

    document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape" }));
    expect(iframe.style.display).toBe("none");

    // The same conversation goes on
    button.click();
    expect(document.querySelectorAll("iframe")).toHaveLength(1);
    expect(iframe.style.display).toBe("block");
  });

  it("puts the form after the script, as tall as it says", async () => {
    await load(form);
    const iframe = script.nextElementSibling;
    expect(iframe.src).toBe(`${HOST}/embed/f/abc`);

    const say = (height, source, origin = HOST) =>
      window.dispatchEvent(
        new MessageEvent("message", {
          source,
          origin,
          data: { blackboexHeight: height },
        }),
      );
    say(700.2, iframe.contentWindow);
    expect(iframe.style.height).toBe("701px");
    say(10, window);
    say(10, iframe.contentWindow, "https://other.example");
    say("a lot", iframe.contentWindow);
    expect(iframe.style.height).toBe("701px");
  });

  it("shows nothing when the page is closed", async () => {
    await load(null);
    expect(document.querySelector("iframe, button")).toBeNull();
  });
});
