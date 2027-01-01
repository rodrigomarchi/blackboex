/**
 * @file Global LiveView hook that shows a moment in the time zone of the browser.
 */
import { localTime } from "../../lib/browser/local_time";

/**
 * Writes `datetime` of a `<time>` as `data-show` asks.
 */
const LocalTime = {
  mounted() {
    this.updated();
  },

  updated() {
    this.el.textContent = localTime(this.el.dateTime, this.el.dataset.show);
  },
};

/**
 * Time hook registered as `LocalTime`.
 */
export default LocalTime;
