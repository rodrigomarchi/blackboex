/**
 * @file Global LiveView hook for the keyboard shortcuts of the API editor.
 */
import { shortcutEvent } from "../../lib/global/keyboard_shortcuts";

/**
 * Sends the event of `data-save` with Mod+S and the one of `data-send` with Mod+Enter.
 */
const KeyboardShortcuts = {
  mounted() {
    this.handleKeyDown = (event) => {
      const name = shortcutEvent(event, this.el.dataset);
      if (!name) return;

      event.preventDefault();
      this.pushEvent(name, {});
    };

    window.addEventListener("keydown", this.handleKeyDown);
  },

  destroyed() {
    window.removeEventListener("keydown", this.handleKeyDown);
  },
};

/**
 * Keyboard shortcut hook registered as `KeyboardShortcuts`.
 */
export default KeyboardShortcuts;
