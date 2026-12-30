/**
 * @file LiveView hook for the field where a person writes in a public chat.
 */

/**
 * Sends with Enter, grows with the text, and keeps the id of the conversation
 * while the tab is open, so a reload goes on with it.
 *
 * The element is the form. `data-key` says which chat it is. The server sends
 * `chat:conversation` with the id after it accepts a message, or with `null`
 * to start again. Until then the text stays in the field.
 */
const ChatComposer = {
  mounted() {
    this.field = this.el.querySelector("textarea");
    this.key = `chat:${this.el.dataset.key}`;

    this.field.addEventListener("input", () => this.resize());
    this.field.addEventListener("keydown", (event) => {
      if (event.key !== "Enter" || event.shiftKey || event.isComposing) return;
      event.preventDefault();
      const button = this.el.querySelector("button[type=submit]");
      const files = this.el.querySelector("[data-role=chosen-file]");
      if (!button.disabled && (files || this.field.value.trim() !== "")) {
        this.el.requestSubmit();
      }
    });

    this.handleEvent("chat:conversation", ({ id }) => {
      if (id) sessionStorage.setItem(this.key, id);
      else sessionStorage.removeItem(this.key);
      this.field.value = "";
      this.resize();
      this.field.focus();
    });

    this.resume();
  },

  // The server forgets the conversation when it restarts
  reconnected() {
    this.resume();
  },

  resume() {
    const id = sessionStorage.getItem(this.key);
    if (id) this.pushEvent("resume", { id });
  },

  resize() {
    this.field.style.height = "auto";
    this.field.style.height = `${this.field.scrollHeight}px`;
  },
};

/**
 * Composer hook registered as `ChatComposer`.
 */
export default ChatComposer;
