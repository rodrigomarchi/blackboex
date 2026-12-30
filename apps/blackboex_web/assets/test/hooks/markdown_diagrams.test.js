/**
 * @file Verifies that the MarkdownDiagrams hook draws the Mermaid blocks of a document.
 */
import { afterEach, describe, expect, it, vi } from "vitest";
import { createMarkdownDiagramsHook } from "../../js/hooks/markdown_diagrams";

/**
 * Mounts the hook on a document with the given HTML.
 * @param {string} html - Rendered Markdown.
 * @param {Function} render - Mermaid renderer.
 * @returns {Promise<HTMLElement>} The element, after the diagrams were drawn.
 */
async function mount(html, render) {
  const el = document.createElement("div");
  el.innerHTML = html;
  await createMarkdownDiagramsHook({ render }).mounted.call({ el });
  return el;
}

const DIAGRAM =
  '<pre><code class="language-mermaid"><span>flowchart LR</span>\n<span>  a--&gt;b</span></code></pre>';

describe("MarkdownDiagrams", () => {
  afterEach(() => vi.restoreAllMocks());

  it("draws each Mermaid block in the place of its source", async () => {
    const render = vi.fn(async () => ({
      svg: '<svg style="max-width: 320px"></svg>',
    }));
    const el = await mount(
      `${DIAGRAM}<pre><code class="language-json">{}</code></pre>`,
      render,
    );

    expect(render).toHaveBeenCalledTimes(1);
    expect(render.mock.calls[0][1]).toBe("flowchart LR\n  a-->b");
    expect(el.querySelector(".document-diagram svg").style.maxWidth).toBe(
      "320px",
    );
    expect(el.querySelector("code.language-mermaid")).toBeNull();
    expect(el.querySelector("code.language-json")).not.toBeNull();
  });

  it("keeps the source when it cannot be drawn", async () => {
    const el = await mount(DIAGRAM, async () => {
      throw new Error("syntax");
    });

    expect(el.querySelector("code.language-mermaid")).not.toBeNull();
  });
});
