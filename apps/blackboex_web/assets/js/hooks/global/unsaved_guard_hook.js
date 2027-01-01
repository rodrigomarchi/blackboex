/**
 * @file Global LiveView hook that asks before changes that are not saved are lost.
 */
import { guardUnsaved } from "../../lib/browser/leaving";
import { watchPendingText } from "../../lib/editor/code_editor";

/**
 * Asks while `data-unsaved` of its element is "true", or an editor inside has text on its way to the server.
 */
const UnsavedGuard = {
  mounted() {
    const pending = watchPendingText(this.el);
    this.stop = guardUnsaved(
      () => pending() || this.el.dataset.unsaved === "true",
    );
  },

  destroyed() {
    this.stop();
  },
};

/**
 * Guard registered as `UnsavedGuard`.
 */
export default UnsavedGuard;
