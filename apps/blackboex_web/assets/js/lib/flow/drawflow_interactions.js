/**
 * @file Drawflow interaction helpers for loading definitions and creating
 * canvas nodes from sidebar drag/drop metadata.
 */
import { blackboexToDrawflow } from "./drawflow_converter";
import { nodeConfig } from "./node_catalog";

/**
 * Imports a serialized flow definition into Drawflow.
 *
 * The definition is converted from the BlackboexFlow format before the import.
 *
 * @param {{import: Function}} editor - Drawflow editor instance.
 * @param {string | null | undefined} definition - JSON string from the hook dataset.
 * @param {(type: string, outputCount: number, data?: object) => string} htmlBuilder - Node HTML renderer used by the converter.
 * @param {(definition: object, htmlBuilder: Function) => object} [convert=blackboexToDrawflow] - BlackboexFlow-to-Drawflow converter.
 * @returns {boolean} True when a valid definition was imported.
 */
export function loadDrawflowDefinition(
  editor,
  definition,
  htmlBuilder,
  convert = blackboexToDrawflow,
) {
  if (!definition) return false;

  try {
    const parsed = JSON.parse(definition);
    if (parsed && parsed.version && parsed.nodes) {
      editor.import(convert(parsed, htmlBuilder));
      return true;
    }
  } catch {
    return false;
  }

  return false;
}

// Half the size of a step, to put its middle where it is wanted
const HALF_NODE = { x: 90, y: 40 };
// From the corner of a step to the next one, with room for the line between them
const NEXT = { x: 260, y: 130 };

/**
 * Converts a point of the window into Drawflow canvas coordinates.
 *
 * The precanvas is what moves and shrinks, so its corner already has the pan.
 *
 * @param {{precanvas: Element, zoom: number}} editor - Drawflow editor viewport state.
 * @param {{x: number, y: number}} point - Point of the window.
 * @returns {{x: number, y: number}} Coordinates in Drawflow canvas space.
 */
export function canvasPosition(editor, point) {
  const corner = editor.precanvas.getBoundingClientRect();

  return {
    x: (point.x - corner.left) / editor.zoom,
    y: (point.y - corner.top) / editor.zoom,
  };
}

// What the panel of a new step already shows, for what a step cannot do without
const FIRST_DATA = {
  delay: { duration_ms: 1000 },
  fail: { message: '"Error: #{input["reason"]}"' },
};

// "Delay", and then "Delay 2": the history and the other steps say the name
function newName(editor, type) {
  const label = nodeConfig[type]?.label || type;
  const nodes = Object.values(editor.export().drawflow.Home.data);
  const names = new Set(nodes.map((node) => node.data?.name));
  let name = label;
  for (let number = 2; names.has(name); number++) name = `${label} ${number}`;
  return name;
}

function addNode(editor, { type, inputs, outputs }, { x, y }, htmlBuilder) {
  const ports = [inputs, outputs].map((count) => parseInt(count || "1", 10));
  const data = { name: newName(editor, type), ...FIRST_DATA[type] };
  const html = htmlBuilder(type, ports[1], data);
  return editor.addNode(type, ...ports, x, y, type, data, html);
}

/**
 * Creates a Drawflow node from sidebar drag metadata.
 *
 * Sidebar items provide node type and port counts through `dataTransfer`.
 * Missing node type means the drop was unrelated and no editor mutation occurs.
 *
 * @param {{addNode: Function, precanvas: Element, zoom: number}} editor - Drawflow editor instance.
 * @param {DragEvent} event - Drop event carrying node metadata.
 * @param {(type: string, outputs: number, data: object) => string} htmlBuilder - Node HTML renderer.
 * @returns {boolean} True when a node was added to the editor.
 */
export function createNodeFromDrop(editor, event, htmlBuilder) {
  event.preventDefault();
  const type = event.dataTransfer.getData("node-type");
  if (!type) return false;

  const inputs = event.dataTransfer.getData("node-inputs");
  const outputs = event.dataTransfer.getData("node-outputs");
  const point = { x: event.clientX, y: event.clientY };
  addNode(
    editor,
    { type, inputs, outputs },
    canvasPosition(editor, point),
    htmlBuilder,
  );
  return true;
}

const freeOutput = (node) =>
  Object.keys(node.outputs || {}).find(
    (port) => node.outputs[port].connections.length === 0,
  );

// The selected step, or the newest one, that still goes nowhere
function stepBefore(editor, nodes) {
  const selected = editor.node_selected?.id.replace("node-", "");
  const newest = [...nodes].sort((a, b) => b.id - a.id);
  const first = nodes.filter((node) => String(node.id) === selected);
  return [...first, ...newest].find(freeOutput);
}

/**
 * Creates a node for who does not drag: with a click, on a phone, or with the keyboard.
 *
 * It goes after the selected step, or after the newest one that has a free output, and is
 * already connected to it. Without one, it goes to the middle of what the canvas shows.
 *
 * @param {{addNode: Function, addConnection: Function, export: Function, container: Element, precanvas: Element, zoom: number}} editor - Drawflow editor instance.
 * @param {HTMLElement} element - Sidebar palette item with node dataset fields.
 * @param {(type: string, outputs: number, data: object) => string} htmlBuilder - Node HTML renderer.
 * @returns {number} Id of the new node.
 */
export function createNextNode(editor, element, htmlBuilder) {
  const { nodeType, nodeInputs, nodeOutputs } = element.dataset;
  const nodes = Object.values(editor.export().drawflow.Home.data);
  const before = nodeInputs === "0" ? undefined : stepBefore(editor, nodes);

  const view = editor.container.getBoundingClientRect();
  const middle = canvasPosition(editor, {
    x: view.left + view.width / 2,
    y: view.top + view.height / 2,
  });
  const place = before
    ? { x: before.pos_x + NEXT.x, y: before.pos_y }
    : { x: middle.x - HALF_NODE.x, y: middle.y - HALF_NODE.y };

  const taken = (node) =>
    Math.abs(node.pos_x - place.x) < HALF_NODE.x * 2 &&
    Math.abs(node.pos_y - place.y) < NEXT.y;
  while (nodes.some(taken)) place.y += NEXT.y;

  const id = addNode(
    editor,
    { type: nodeType, inputs: nodeInputs, outputs: nodeOutputs },
    place,
    htmlBuilder,
  );
  if (before)
    editor.addConnection(before.id, id, freeOutput(before), "input_1");
  return id;
}

/**
 * Copies sidebar node metadata into a dragstart event.
 *
 * The Drawflow drop handler reads these keys to decide which node type to
 * create and how many input/output ports it should start with.
 *
 * @param {HTMLElement} element - Sidebar palette item with node dataset fields.
 * @param {DragEvent} event - Dragstart event with a writable dataTransfer object.
 * @returns {void}
 */
export function setSidebarDragData(element, event) {
  event.dataTransfer.setData("node-type", element.dataset.nodeType);
  event.dataTransfer.setData("node-label", element.dataset.nodeLabel);
  event.dataTransfer.setData("node-inputs", element.dataset.nodeInputs);
  event.dataTransfer.setData("node-outputs", element.dataset.nodeOutputs);
}
