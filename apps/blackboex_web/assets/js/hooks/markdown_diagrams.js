/**
 * @file LiveView hook that draws the Mermaid blocks of a rendered Markdown document.
 */
import { enqueueRender, fitSvg } from "../lib/tiptap/code_block_lang";

let count = 0;

/**
 * Builds the hook with an injectable renderer for tests.
 * @param {object} options - Hook dependency overrides.
 * @param {Function} options.render - Renders Mermaid source, returns a promise of `{svg}`.
 * @returns {LiveViewHook} LiveView hook object.
 */
export function createMarkdownDiagramsHook({ render = enqueueRender } = {}) {
  return {
    async mounted() {
      const blocks = [...this.el.querySelectorAll("code.language-mermaid")];

      for (const code of blocks) {
        try {
          const { svg } = await render(
            `document-diagram-${++count}`,
            code.textContent,
          );
          const figure = document.createElement("figure");
          figure.className = "document-diagram";
          figure.innerHTML = svg;
          const drawn = figure.querySelector("svg");
          const width = parseFloat(drawn?.style.maxWidth);
          fitSvg(drawn);
          // A small diagram keeps its size instead of filling the page
          if (width) drawn.style.maxWidth = `${width}px`;
          code.closest("pre").replaceWith(figure);
        } catch {
          // The source is still there to read
        }
      }
    },
  };
}

/** Hook registered as `MarkdownDiagrams`. */
export default createMarkdownDiagramsHook();
