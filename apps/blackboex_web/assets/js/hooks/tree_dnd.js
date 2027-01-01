/**
 * @file LiveView hook to drag, reorder, and nest the items of a tree.
 */
import Sortable from "../../vendor/sortable.js";
import {
  buildMoveNodePayload,
  createSortables,
  destroySortables,
  undoMove,
} from "../lib/ui/tree_dnd";

/**
 * Sortable-backed hook for trees.
 *
 * The server renders tree lists with `data-parent-*` and items with `data-node-*`. On drop the
 * hook pushes `move_node` to the hook target. A server that refuses answers `{moved: false}`,
 * and the item goes back. `data-tree-handle` is the selector of the part that drags.
 */
const TreeDnD = {
  mounted() {
    this.initSortables();
  },

  updated() {
    this.destroySortables();
    this.initSortables();
  },

  destroyed() {
    this.destroySortables();
  },

  initSortables() {
    this.sortables = createSortables(this.el, Sortable, (evt) => {
      this.pushEventTo(
        this.el,
        "move_node",
        buildMoveNodePayload(evt),
        (reply) => {
          if (reply.moved === false) undoMove(evt);
        },
      );
    });
  },

  destroySortables() {
    destroySortables(this.sortables);
    this.sortables = [];
  },
};

/**
 * Tree drag-and-drop hook registered as `TreeDnD`.
 */
export default TreeDnD;
export { buildMoveNodePayload };
