/**
 * @file Verifies the questions that the code of the browser asks, and how an address is read.
 */
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { askText, askYesNo, readAddress } from "../../../js/lib/ui/ask";

const find = (selector) => document.querySelector(`#ask ${selector}`);

beforeEach(() => {
  HTMLDialogElement.prototype.showModal = function () {
    this.open = true;
  };
  HTMLDialogElement.prototype.close = function () {
    this.open = false;
  };
});

afterEach(() => {
  document.body.innerHTML = "";
});

describe("askYesNo", () => {
  const question = { title: "Leave?", text: "It is lost.", accept: "Leave" };

  it("shows the question, starts at Cancel and gives yes", async () => {
    const answer = askYesNo(question);
    expect(find("h3").textContent).toBe("Leave?");
    expect(find("p").textContent).toBe("It is lost.");
    expect(document.activeElement).toBe(find("[data-role=cancel]"));
    expect(find("input")).toBeNull();

    find("[data-role=accept]").click();
    expect(await answer).toBe(true);
    expect(document.querySelector("#ask")).toBeNull();
  });

  it("is no for Cancel and for Escape", async () => {
    const cancelled = askYesNo(question);
    find("[data-role=cancel]").click();
    expect(await cancelled).toBe(false);

    const escaped = askYesNo(question);
    document.querySelector("#ask").dispatchEvent(new Event("cancel"));
    expect(await escaped).toBe(false);
  });
});

describe("askText", () => {
  const question = {
    title: "Link",
    label: "Address",
    accept: "Add",
    read: readAddress,
  };

  it("says what is wrong, and then gives what was read", async () => {
    const answer = askText(question);
    expect(document.activeElement).toBe(find("input"));
    find("[data-role=accept]").click();
    expect(find("#ask-error").textContent).toBe("Write an address.");

    find("input").value = " example.com ";
    find("[data-role=accept]").click();
    expect(await answer).toBe("https://example.com");
  });

  it("gives null when the person gives up", async () => {
    const answer = askText(question);
    find("input").value = "example.com";
    find("[data-role=cancel]").click();
    expect(await answer).toBeNull();
  });
});

describe("readAddress", () => {
  it("accepts sites, with or without https, and addresses of this site", () => {
    for (const [text, value] of [
      ["https://a.com/b?c=1", "https://a.com/b?c=1"],
      ["http://localhost:4010", "http://localhost:4010"],
      ["localhost:4010/x", "https://localhost:4010/x"],
      ["//a.com", "https://a.com"],
      ["/orgs/a", "/orgs/a"],
      ["#part", "#part"],
    ]) {
      expect(readAddress(text)).toEqual({ value });
    }
  });

  it("refuses what is not an address, and the kinds that do not fit", () => {
    for (const text of ["javascript:alert(1)", "two words", "mailto:a@b.co"]) {
      expect(readAddress(text)).toHaveProperty("error");
    }
    expect(readAddress("mailto:a@b.co", ["mailto:"])).toEqual({
      value: "mailto:a@b.co",
    });
  });
});
