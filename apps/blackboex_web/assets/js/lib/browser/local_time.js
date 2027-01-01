/**
 * @file Moments in the time zone of the browser.
 */
const SHOWS = {
  moment: {
    year: "numeric",
    month: "short",
    day: "numeric",
    hour: "2-digit",
    minute: "2-digit",
  },
  day: { year: "numeric", month: "short", day: "numeric" },
  clock: { hour: "2-digit", minute: "2-digit", second: "2-digit" },
};

/**
 * Writes a moment as the server does, but in another time zone.
 * @param {string} iso - The moment, in UTC.
 * @param {string} show - "moment", "day" or "clock".
 * @param {string} [timeZone] - The one of the browser when it is missing.
 * @returns {string} For example "Jan 1, 2027, 13:53".
 */
export function localTime(iso, show, timeZone) {
  return new Intl.DateTimeFormat("en-US", {
    ...SHOWS[show],
    hourCycle: "h23",
    timeZone,
  }).format(new Date(iso));
}
