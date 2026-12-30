/**
 * @file LiveView hook for a page that is inside another site.
 */

/**
 * Says to the site how tall the page is, each time it changes, so the frame has no scroll bar.
 * `embed.js` hears it.
 */
const FrameHeight = {
  mounted() {
    this.observer = new ResizeObserver(() => {
      window.parent.postMessage({ blackboexHeight: this.el.offsetHeight }, "*");
    });
    this.observer.observe(this.el);
  },

  destroyed() {
    this.observer.disconnect();
  },
};

/**
 * Hook registered as `FrameHeight`.
 */
export default FrameHeight;
