/**
 * @file Sortable.js helpers to move and nest the items of a tree in LiveView.
 */
/**
 * Converts a Sortable drop event into the payload of the `move_node` event.
 * @param {{item: HTMLElement, to: HTMLElement, newIndex: number}} evt - Sortable onEnd event.
 * @returns {{node_id: string | undefined, node_type: string | undefined, new_parent_type: string | undefined, new_parent_id: string | undefined, new_index: number}} LiveView move payload.
 */
export function buildMoveNodePayload(evt) {
  const item = evt.item;
  const newList = evt.to;

  return {
    node_id: item.dataset.nodeId,
    node_type: item.dataset.nodeType,
    new_parent_type: newList.dataset.parentType,
    new_parent_id: newList.dataset.parentId,
    new_index: evt.newIndex,
  };
}

/**
 * Puts a dropped item back where it was. The server draws the new order when it accepts the move.
 * @param {{item: HTMLElement, from: HTMLElement, oldIndex: number}} evt - Sortable onEnd event.
 * @returns {void}
 */
export function undoMove(evt) {
  evt.item.remove();
  evt.from.insertBefore(evt.item, evt.from.children[evt.oldIndex] || null);
}

/**
 * Attaches Sortable to every list of a tree. An item only moves inside its own tree.
 * @param {HTMLElement} root - Hook root that contains `[data-tree-list]` containers.
 * @param {{create: Function}} Sortable - Sortable.js constructor namespace.
 * @param {Function} onMove - Receives the Sortable event of each drop in another place.
 * @returns {Array<{destroy: Function}>} Sortable instances that must be destroyed with the hook.
 */
export function createSortables(root, Sortable, onMove) {
  return [...root.querySelectorAll("[data-tree-list]")].map((list) =>
    Sortable.create(list, {
      group: root.id || "tree",
      delay: 150,
      delayOnTouchOnly: true,
      animation: 120,
      draggable: "[data-tree-item]",
      handle: root.dataset.treeHandle,
      emptyInsertThreshold: 8,
      onEnd: (evt) => {
        if (evt.from !== evt.to || evt.oldIndex !== evt.newIndex) onMove(evt);
      },
    }),
  );
}

/**
 * Tears down all Sortable instances of a tree.
 * @param {Array<{destroy: Function}>} sortables - Instances returned by `createSortables`.
 * @returns {void}
 */
export function destroySortables(sortables) {
  sortables.forEach((sortable) => sortable.destroy());
}
