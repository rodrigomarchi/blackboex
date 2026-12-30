/**
 * @file Global LiveView hook that closes a notice by itself.
 */
export const FLASH_TIMEOUT_MS = 5000;

/**
 * Closes the notice as a click on it does, some time after its last message. The time stops while
 * the pointer is over it.
 */
const FlashTimeout = {
  mounted() {
    this.wait = () => {
      clearTimeout(this.timer);
      this.timer = setTimeout(() => this.el.click(), FLASH_TIMEOUT_MS);
    };
    this.hold = () => clearTimeout(this.timer);

    this.el.addEventListener("mouseenter", this.hold);
    this.el.addEventListener("mouseleave", this.wait);
    this.wait();
  },

  updated() {
    this.wait();
  },

  destroyed() {
    clearTimeout(this.timer);
  },
};

/**
 * Notice hook registered as `FlashTimeout`.
 */
export default FlashTimeout;
