/**
 * @file Verifies Tiptap bubble menu DOM and link command behavior.
 *
 * Covers creation of mark/alignment buttons with `data-action` attributes and
 * the link prompt flow that restores the original selection before applying a
 * `_blank` link mark.
 */
import {
  createBubbleMenuEl,
  promptForLink,
} from "../../../js/lib/tiptap/bubble_menu";

describe("bubble menu helpers", () => {
  it("creates action buttons", () => {
    const menu = createBubbleMenuEl(document);
    expect(menu.querySelector("[data-action='bold']")).toBeTruthy();
    expect(menu.querySelector("[data-action='align-left']")).toBeTruthy();
  });

  it("asks for links and restores selection", async () => {
    const run = vi.fn();
    const chain = {
      focus: () => chain,
      setTextSelection: vi.fn(() => chain),
      setLink: vi.fn(() => chain),
      run,
    };
    const editor = {
      isActive: () => false,
      state: { selection: { from: 1, to: 4 } },
      chain: () => chain,
    };

    await promptForLink(editor, async () => "https://example.com");

    expect(chain.setTextSelection).toHaveBeenCalledWith({ from: 1, to: 4 });
    expect(chain.setLink).toHaveBeenCalledWith({
      href: "https://example.com",
      target: "_blank",
    });
    expect(run).toHaveBeenCalled();

    chain.setLink.mockClear();
    await promptForLink(editor, async () => null);
    expect(chain.setLink).not.toHaveBeenCalled();
  });
});
