/**
 * @file Verifies that moments are written in the time zone of the browser.
 */
import { afterEach, describe, expect, it } from "vitest";
import LocalTime from "../../../js/hooks/global/local_time_hook";
import { localTime } from "../../../js/lib/browser/local_time";
import { cleanupDOM, mountHook } from "../../helpers/hook_helper";

describe("LocalTime", () => {
  afterEach(() => cleanupDOM());

  it("writes each kind of time in a time zone", () => {
    const at = "2027-01-01T02:05:09.123Z";
    const zone = "America/Sao_Paulo";
    expect(localTime(at, "moment", zone)).toBe("Dec 31, 2026, 23:05");
    expect(localTime(at, "day", zone)).toBe("Dec 31, 2026");
    expect(localTime(at, "clock", zone)).toBe("23:05:09");
    expect(localTime("2027-01-01T00:05:00Z", "clock", "UTC")).toBe("00:05:00");
  });

  it("changes the text of its element, also after a patch", () => {
    const el = document.createElement("time");
    el.dateTime = "2027-01-01T12:00:00Z";
    el.dataset.show = "day";
    document.body.appendChild(el);
    const hook = mountHook(LocalTime, el);
    expect(el.textContent).toBe("Jan 1, 2027");

    el.dateTime = "2027-02-03T12:00:00Z";
    hook.updated();
    expect(el.textContent).toBe("Feb 3, 2027");
  });
});
