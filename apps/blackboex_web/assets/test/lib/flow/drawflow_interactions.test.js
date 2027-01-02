/**
 * @file Verifies Drawflow interaction contracts used by the canvas hook.
 *
 * Covers importing canonical BlackboexFlow definitions, translating browser drop
 * coordinates into Drawflow canvas coordinates, and copying sidebar node metadata
 * into `dataTransfer` so dragged node creation remains independent from DOM text.
 */
import { describe, expect, it, vi } from "vitest";
import {
  createNodeFromDrop,
  createNextNode,
  loadDrawflowDefinition,
  setSidebarDragData,
} from "../../../js/lib/flow/drawflow_interactions";

describe("drawflow interactions", () => {
  it("loads BlackboexFlow definitions through the converter", () => {
    const editor = { import: vi.fn() };
    const convert = vi.fn(() => ({ drawflow: { Home: { data: {} } } }));
    const definition = JSON.stringify({ version: "1.0", nodes: [], edges: [] });

    expect(loadDrawflowDefinition(editor, definition, vi.fn(), convert)).toBe(
      true,
    );
    expect(editor.import).toHaveBeenCalledWith({
      drawflow: { Home: { data: {} } },
    });
  });

  // A canvas of 400x300 at (56, 48), moved by (20, 10) and seen at half the size
  const canvas = (nodes = [], selected) => ({
    node_selected: selected && { id: `node-${selected}` },
    zoom: 0.5,
    container: {
      getBoundingClientRect: () => ({
        left: 56,
        top: 48,
        width: 400,
        height: 300,
      }),
    },
    precanvas: {
      getBoundingClientRect: () => ({ left: 76, top: 58 }),
      querySelector: () => null,
    },
    drawflow: {
      drawflow: {
        Home: {
          data: Object.fromEntries(nodes.map((node) => [node.id, node])),
        },
      },
    },
    export: () => ({
      drawflow: {
        Home: {
          data: Object.fromEntries(nodes.map((node) => [node.id, node])),
        },
      },
    }),
    addNode: vi.fn(() => 9),
    addConnection: vi.fn(),
    removeSingleConnection: vi.fn(),
    updateConnectionNodes: vi.fn(),
  });
  const node = (id, pos_x, pos_y, outputs) => ({
    id,
    pos_x,
    pos_y,
    outputs: Object.fromEntries(
      outputs.map((to, index) => [
        `output_${index + 1}`,
        { connections: to ? [{ node: to, output: "input_1" }] : [] },
      ]),
    ),
  });
  const item = (type, inputs, outputs) => {
    const element = document.createElement("div");
    Object.assign(element.dataset, {
      nodeType: type,
      nodeInputs: inputs,
      nodeOutputs: outputs,
    });
    return element;
  };
  const positionOf = (editor) => editor.addNode.mock.calls[0].slice(3, 5);

  it("creates a node where it was dropped", () => {
    const editor = canvas();
    const values = {
      "node-type": "http_request",
      "node-inputs": "1",
      "node-outputs": "2",
    };
    const event = {
      preventDefault: vi.fn(),
      clientX: 176,
      clientY: 258,
      dataTransfer: { getData: (key) => values[key] },
    };

    expect(createNodeFromDrop(editor, event, (type) => type)).toBe(
      editor.addNode.mock.results[0].value,
    );

    expect(editor.addNode).toHaveBeenCalledWith(
      "http_request",
      1,
      2,
      200,
      400,
      "http_request",
      { name: "HTTP Request" },
      "http_request",
    );
  });

  it("creates no node when what was dropped is not a step", () => {
    const editor = canvas();
    const event = {
      preventDefault: vi.fn(),
      dataTransfer: { getData: () => "" },
    };

    expect(createNodeFromDrop(editor, event, (type) => type)).toBeNull();
    expect(editor.addNode).not.toHaveBeenCalled();
  });

  const html = (type) => type;

  it("creates the first node at the left, with space for the next ones", () => {
    const editor = canvas();
    expect(createNextNode(editor, item("start", "0", "1"), html)).toBe(9);
    expect(editor.addNode.mock.calls[0].slice(0, 3)).toEqual(["start", 0, 1]);
    expect(positionOf(editor)).toEqual([30, 240]);
    expect(editor.addConnection).not.toHaveBeenCalled();
  });

  it("gives a name that no other step has, and what the step cannot do without", () => {
    const first = { ...node(1, 0, 0, [null]), data: { name: "Delay" } };
    const editor = canvas([first]);
    createNextNode(editor, item("delay", "1", "1"), html);
    expect(editor.addNode.mock.calls[0][6]).toEqual({
      name: "Delay 2",
      duration_ms: 1000,
    });
  });

  it("puts a node after the newest one that goes nowhere, and connects them", () => {
    const editor = canvas([
      node(1, 0, 0, ["2"]),
      node(2, 260, 0, [null]),
      node(3, 520, 0, []),
    ]);
    createNextNode(editor, item("delay", "1", "1"), html);
    // The place after the second one is taken
    expect(positionOf(editor)).toEqual([520, 130]);
    expect(editor.addConnection).toHaveBeenCalledWith(
      2,
      9,
      "output_1",
      "input_1",
    );
  });

  it("the selected step comes first, by its first free branch", () => {
    const nodes = [node(1, 0, 0, ["3", null]), node(3, 260, 0, [null])];
    const editor = canvas(nodes, "1");
    createNextNode(editor, item("end", "1", "0"), html);
    expect(positionOf(editor)).toEqual([260, 130]);
    expect(editor.addConnection).toHaveBeenCalledWith(
      1,
      9,
      "output_2",
      "input_1",
    );
  });

  it("goes in the middle of a line when the selected step already goes somewhere", () => {
    const nodes = [
      node(1, 0, 0, ["2"]),
      node(2, 260, 0, ["3"]),
      node(3, 520, 0, []),
      node(4, 260, 260, []),
    ];
    const editor = canvas(nodes, "1");
    createNextNode(editor, item("delay", "1", "1"), html);

    expect(positionOf(editor)).toEqual([260, 0]);
    expect(nodes.map((node) => node.pos_x)).toEqual([0, 520, 780, 260]);
    expect(editor.removeSingleConnection).toHaveBeenCalledWith(
      1,
      "2",
      "output_1",
      "input_1",
    );
    expect(editor.addConnection.mock.calls).toEqual([
      [9, "2", "output_1", "input_1"],
      [1, 9, "output_1", "input_1"],
    ]);
  });

  it("a step without an exit starts another branch of the selected one", () => {
    const editor = canvas([node(1, 0, 0, ["2"]), node(2, 260, 0, [])], "1");
    createNextNode(editor, item("fail", "1", "0"), html);
    expect(positionOf(editor)).toEqual([260, 130]);
    expect(editor.removeSingleConnection).not.toHaveBeenCalled();
    expect(editor.addConnection.mock.calls).toEqual([
      [1, 9, "output_1", "input_1"],
    ]);
  });

  it("never connects a step that receives nothing", () => {
    const editor = canvas([node(1, 0, 0, [null])]);
    createNextNode(editor, item("start", "0", "1"), html);
    expect(editor.addConnection).not.toHaveBeenCalled();
  });

  it("copies sidebar node metadata into drag data", () => {
    const element = document.createElement("div");
    element.dataset.nodeType = "condition";
    element.dataset.nodeLabel = "Condition";
    element.dataset.nodeInputs = "1";
    element.dataset.nodeOutputs = "2";
    const event = { dataTransfer: { setData: vi.fn() } };

    setSidebarDragData(element, event);

    expect(event.dataTransfer.setData).toHaveBeenCalledWith(
      "node-type",
      "condition",
    );
    expect(event.dataTransfer.setData).toHaveBeenCalledWith(
      "node-outputs",
      "2",
    );
  });
});
