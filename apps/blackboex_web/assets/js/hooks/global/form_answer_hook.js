/**
 * @file LiveView hook for a public form that shows what its flow answers.
 */
import { recall, remember } from "../../lib/browser/session_memory";

/**
 * Keeps the id of the answer while the tab is open, because a flow can take
 * time or wait for a person. So a reload, or a server that restarts, shows
 * the answer and not an empty form to send again.
 *
 * `data-key` says which form it is. The server sends `form:answer` with the
 * id, or with `null` when the person starts another one.
 */
const FormAnswer = {
  mounted() {
    this.key = `form:${this.el.dataset.key}`;
    this.handleEvent("form:answer", ({ id }) => remember(this.key, id));
    this.resume();
  },

  reconnected() {
    this.resume();
  },

  resume() {
    const id = recall(this.key);
    if (id) this.pushEvent("resume", { id });
  },
};

/**
 * Hook registered as `FormAnswer`.
 */
export default FormAnswer;
