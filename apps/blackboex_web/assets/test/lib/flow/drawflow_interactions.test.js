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
  createNodeInTheMiddle,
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
  const canvas = (positions = []) => ({
    zoom: 0.5,
    container: {
      getBoundingClientRect: () => ({
        left: 56,
        top: 48,
        width: 400,
        height: 300,
      }),
    },
    precanvas: { getBoundingClientRect: () => ({ left: 76, top: 58 }) },
    export: () => ({
      drawflow: {
        Home: {
          data: Object.fromEntries(
            positions.map(([pos_x, pos_y], id) => [id, { pos_x, pos_y }]),
          ),
        },
      },
    }),
    addNode: vi.fn(),
  });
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

    expect(createNodeFromDrop(editor, event, (type) => type)).toBe(true);

    expect(editor.addNode).toHaveBeenCalledWith(
      "http_request",
      1,
      2,
      200,
      400,
      "http_request",
      {},
      "http_request",
    );
  });

  it("creates no node when what was dropped is not a step", () => {
    const editor = canvas();
    const event = {
      preventDefault: vi.fn(),
      dataTransfer: { getData: () => "" },
    };

    expect(createNodeFromDrop(editor, event, (type) => type)).toBe(false);
    expect(editor.addNode).not.toHaveBeenCalled();
  });

  it("creates a node in the middle of what is on the screen", () => {
    const item = document.createElement("div");
    item.dataset.nodeType = "delay";
    item.dataset.nodeInputs = "1";
    item.dataset.nodeOutputs = "1";

    const editor = canvas();
    createNodeInTheMiddle(editor, item, (type) => type);
    const [x, y] = positionOf(editor);
    expect(editor.addNode.mock.calls[0].slice(0, 3)).toEqual(["delay", 1, 1]);
    expect([x, y]).toEqual([270, 240]);

    // And not over another one
    const busy = canvas([[x, y]]);
    createNodeInTheMiddle(busy, item, (type) => type);
    expect(positionOf(busy)).toEqual([x + 40, y + 40]);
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
