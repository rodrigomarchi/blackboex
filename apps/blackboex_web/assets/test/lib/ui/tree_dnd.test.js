/**
 * @file Verifies Sortable event normalization for tree moves.
 *
 * Covers the `move_node` payload assembled from dragged item `data-node-*`,
 * destination list `data-parent-*`, and Sortable's new child index.
 */
import { describe, expect, it, vi } from "vitest";
import {
  buildMoveNodePayload,
  createSortables,
  undoMove,
} from "../../../js/lib/ui/tree_dnd";

describe("tree dnd helpers", () => {
  it("builds move_node payload from Sortable event", () => {
    const item = document.createElement("li");
    item.dataset.nodeId = "api-1";
    item.dataset.nodeType = "api";
    const list = document.createElement("ul");
    list.dataset.parentType = "project";
    list.dataset.parentId = "project-1";

    expect(buildMoveNodePayload({ item, to: list, newIndex: 2 })).toEqual({
      node_id: "api-1",
      node_type: "api",
      new_parent_type: "project",
      new_parent_id: "project-1",
      new_index: 2,
    });
  });

  it("puts a refused item back", () => {
    const from = document.createElement("ul");
    const to = document.createElement("ul");
    from.innerHTML = "<li>a</li><li>b</li><li>c</li>";
    const item = from.children[1];
    to.append(item);

    undoMove({ item, from, oldIndex: 1 });
    expect(from.textContent).toBe("abc");
    expect(to.children).toHaveLength(0);
  });

  it("ignores a drop in the same place, and keeps an item in its tree", () => {
    const root = document.createElement("div");
    root.id = "pages";
    root.innerHTML = "<ul data-tree-list></ul>";
    const list = root.firstChild;
    const options = [];
    const onMove = vi.fn();
    createSortables(root, { create: (_el, o) => options.push(o) }, onMove);

    expect(options[0].group).toBe("pages");
    options[0].onEnd({ from: list, to: list, oldIndex: 1, newIndex: 1 });
    expect(onMove).not.toHaveBeenCalled();
    options[0].onEnd({ from: list, to: list, oldIndex: 1, newIndex: 0 });
    expect(onMove).toHaveBeenCalledOnce();
  });
});
