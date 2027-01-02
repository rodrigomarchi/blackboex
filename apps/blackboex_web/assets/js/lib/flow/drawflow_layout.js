/**
 * @file Drawflow viewport fitting and dagre auto-layout helpers.
 */
import dagre from "../../../vendor/dagre.min.js";
import { updateAllOutputLabels } from "./node_catalog";

/**
 * Puts the corner of the canvas at a point of the screen, with the zoom of the editor.
 *
 * The canvas shrinks around its middle, not around its corner, so the corner moves with the zoom.
 *
 * @param {object} editor - Drawflow editor instance.
 * @param {number} x - Where the corner goes, from the left of the container.
 * @param {number} y - Where the corner goes, from the top of the container.
 * @returns {void}
 */
function moveCorner(editor, x, y) {
  const { container, precanvas, zoom } = editor;
  editor.canvas_x = x - (container.clientWidth / 2) * (1 - zoom);
  editor.canvas_y = y - (container.clientHeight / 2) * (1 - zoom);
  precanvas.style.transform = `translate(${editor.canvas_x}px, ${editor.canvas_y}px) scale(${zoom})`;
}

/**
 * Keeps where the canvas was before we moved it to show a step behind a panel, so closing the panel
 * brings it back. When the person moved it since, it stays where the person left it.
 *
 * @param {object} editor - Drawflow editor instance.
 * @returns {{show: (id: string | number) => void, back: () => void}} `show` is `showNode`.
 */
export function visibleStep(editor) {
  let before = null;
  let moved = null;
  const now = () => [editor.canvas_x, editor.canvas_y, editor.zoom];
  const same = (one, other) => one?.every((value, i) => value === other[i]);

  return {
    show(id) {
      const was = now();
      showNode(editor, id);
      if (same(was, now())) return;
      if (!same(moved, was)) before = was;
      moved = now();
    },
    back() {
      if (same(moved, now())) {
        [editor.canvas_x, editor.canvas_y] = before;
        editor.precanvas.style.transform = `translate(${before[0]}px, ${before[1]}px) scale(${editor.zoom})`;
      }
      before = moved = null;
    },
  };
}

/**
 * Fits the Drawflow canvas around every rendered node.
 *
 * Node dimensions are measured from the DOM when possible, then the editor pan
 * and zoom are updated directly and a Drawflow `zoom` event is dispatched so
 * toolbar UI can stay in sync.
 *
 * It never makes the steps larger than their real size.
 * A flow that is too large even for the smallest zoom begins at its first step, on the left.
 *
 * @param {object} editor - Drawflow editor instance with export/container/precanvas viewport state.
 * @param {{min?: number, max?: number}} [zoom] - The zoom that the view can have.
 * @returns {void}
 */
export function fitView(editor, { min = editor.zoom_min, max = 1 } = {}) {
  const data = editor.export();
  const homeData = data.drawflow?.Home?.data;
  if (!homeData || Object.keys(homeData).length === 0) return;

  const nodes = Object.values(homeData);
  const padding = 80;

  let minX = Infinity,
    minY = Infinity,
    maxX = -Infinity,
    maxY = -Infinity;
  nodes.forEach((n) => {
    const el = document.querySelector(`#node-${n.id}`);
    const w = el ? el.offsetWidth : 200;
    const h = el ? el.offsetHeight : 80;
    if (n.pos_x < minX) minX = n.pos_x;
    if (n.pos_y < minY) minY = n.pos_y;
    if (n.pos_x + w > maxX) maxX = n.pos_x + w;
    if (n.pos_y + h > maxY) maxY = n.pos_y + h;
  });

  const graphW = maxX - minX + padding * 2;
  const graphH = maxY - minY + padding * 2;
  const container = editor.container;
  const containerW = container.clientWidth;
  const containerH = container.clientHeight;

  const scaleX = containerW / graphW;
  const scaleY = containerH / graphH;
  const scale = Math.min(scaleX, scaleY, max);
  const clampedScale = Math.max(scale, min);

  editor.zoom = clampedScale;
  moveCorner(
    editor,
    -(minX - padding) * clampedScale +
      Math.max((containerW - graphW * clampedScale) / 2, 0),
    -(minY - padding) * clampedScale + (containerH - graphH * clampedScale) / 2,
  );
  editor.dispatch("zoom", clampedScale);
}

/**
 * The first view of a flow: all of it, but never so small that nobody can read the steps.
 *
 * @param {object} editor - Drawflow editor instance.
 * @returns {void}
 */
export function openView(editor) {
  fitView(editor, { min: 0.6 });
}

/**
 * Brings a node to the middle of the canvas, with the zoom the person chose.
 *
 * @param {object} editor - Drawflow editor instance.
 * @param {string | number} id - Drawflow node id.
 * @returns {void}
 */
export function centerNode(editor, id) {
  const el = editor.container.querySelector(`#node-${id}`);
  if (!el) return;

  const { container, zoom } = editor;
  moveCorner(
    editor,
    container.clientWidth / 2 - (el.offsetLeft + el.offsetWidth / 2) * zoom,
    container.clientHeight / 2 - (el.offsetTop + el.offsetHeight / 2) * zoom,
  );
}

/**
 * Brings a node to the middle of the canvas only when a part of it is out of the screen.
 *
 * @param {object} editor - Drawflow editor instance.
 * @param {string | number} id - Drawflow node id.
 * @returns {void}
 */
export function showNode(editor, id) {
  const el = editor.container.querySelector(`#node-${id}`);
  if (!el) return;

  const view = editor.container.getBoundingClientRect();
  const node = el.getBoundingClientRect();
  const inside =
    node.left >= view.left &&
    node.right <= view.right &&
    node.top >= view.top &&
    node.bottom <= view.bottom;
  if (!inside) centerNode(editor, id);
}

/**
 * Applies a left-to-right dagre layout to the current Drawflow graph.
 *
 * Drawflow stores node coordinates in its exported JSON, so this mutates the
 * exported payload, clears the editor, imports the new payload, then schedules
 * condition branch labels to be rebuilt after Drawflow recreates the DOM.
 *
 * @param {object} editor - Drawflow editor instance.
 * @param {{nodesep?: number, ranksep?: number}} [opts={}] - Dagre spacing overrides.
 * @returns {void}
 */
export function autoLayout(editor, opts = {}) {
  const data = editor.export();
  const homeData = data.drawflow?.Home?.data;
  if (!homeData || Object.keys(homeData).length === 0) return;

  const nodesep = opts.nodesep || 60;
  const ranksep = opts.ranksep || 120;

  const g = new dagre.graphlib.Graph();
  g.setGraph({ rankdir: "LR", nodesep, ranksep, marginx: 80, marginy: 80 });
  g.setDefaultEdgeLabel(() => ({}));

  // Add nodes with measured dimensions
  Object.keys(homeData).forEach((id) => {
    const el = document.querySelector(`#node-${id}`);
    const w = el ? el.offsetWidth : 200;
    const h = el ? el.offsetHeight : 80;
    g.setNode(id, { width: w + 20, height: h + 20 });
  });

  // Add edges from connections
  Object.entries(homeData).forEach(([id, node]) => {
    Object.values(node.outputs || {}).forEach((output) => {
      output.connections.forEach((conn) => {
        g.setEdge(id, conn.node);
      });
    });
  });

  dagre.layout(g);

  // Apply positions — dagre gives center coords, drawflow uses top-left
  g.nodes().forEach((nodeId) => {
    const layoutNode = g.node(nodeId);
    const dfNode = homeData[nodeId];
    if (dfNode && layoutNode) {
      dfNode.pos_x = layoutNode.x - layoutNode.width / 2;
      dfNode.pos_y = layoutNode.y - layoutNode.height / 2;
    }
  });

  editor.clear();
  editor.import(data);

  // Re-render condition branch labels after import
  setTimeout(() => updateAllOutputLabels(editor), 100);
}

/**
 * Updates the toolbar's zoom label from the editor zoom value.
 * @param {{zoom: number}} editor - Drawflow editor viewport state.
 * @param {Element} toolbar - Toolbar root containing `[data-zoom-label]`.
 * @returns {void}
 */
export function updateZoomLabel(editor, toolbar) {
  const label = toolbar.querySelector("[data-zoom-label]");
  if (label) label.textContent = `${Math.round(editor.zoom * 100)}%`;
}
