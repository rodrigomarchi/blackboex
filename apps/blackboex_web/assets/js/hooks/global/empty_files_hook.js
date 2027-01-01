/**
 * @file Global LiveView hook that says when a chosen file has nothing inside.
 */
/**
 * LiveView never sends an empty file, and says nothing about it. Shows its element, with the names
 * in `[data-names]`, while the last choice for the input `data-upload` had such files.
 */
const EmptyFiles = {
  mounted() {
    const ref = this.el.dataset.upload;
    this.onInput = (event) => {
      if (event.target.id === ref) this.check(event.target.files);
    };
    this.onDrop = (event) => {
      if (event.target.closest?.(`[phx-drop-target="${ref}"]`))
        this.check(event.dataTransfer?.files);
    };
    window.addEventListener("input", this.onInput, true);
    window.addEventListener("drop", this.onDrop, true);
  },

  check(files) {
    const names = [...(files || [])].filter((f) => f.size === 0);
    this.el.hidden = names.length === 0;
    this.el.querySelector("[data-names]").textContent = names
      .map((file) => file.name)
      .join(", ");
  },

  destroyed() {
    window.removeEventListener("input", this.onInput, true);
    window.removeEventListener("drop", this.onDrop, true);
  },
};

/**
 * Notice registered as `EmptyFiles`.
 */
export default EmptyFiles;
