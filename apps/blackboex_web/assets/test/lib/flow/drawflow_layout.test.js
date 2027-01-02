/**
 * @file Verifies Drawflow viewport helpers used by toolbar and execution layout.
 *
 * The tests pin zoom label formatting and the `fitView` behavior that measures
 * rendered node dimensions, updates the precanvas transform, and dispatches a
 * Drawflow zoom event after fitting the graph into the canvas container.
 */
import { describe, expect, it, vi } from "vitest";
import {
  centerNode,
  fitView,
  openView,
  updateZoomLabel,
  visibleStep,
} from "../../../js/lib/flow/drawflow_layout";

describe("drawflow layout", () => {
  it("updates toolbar zoom labels", () => {
    const toolbar = document.createElement("div");
    toolbar.innerHTML = "<span data-zoom-label></span>";

    updateZoomLabel({ zoom: 1.25 }, toolbar);

    expect(toolbar.querySelector("[data-zoom-label]").textContent).toBe("125%");
  });

  it("puts the canvas back after a panel closes, unless the person moved it", () => {
    const container = document.createElement("div");
    container.innerHTML = '<div id="node-2"></div>';
    container.getBoundingClientRect = () => ({
      left: 0,
      right: 400,
      top: 0,
      bottom: 600,
    });
    const behind = { left: 500, right: 600, top: 0, bottom: 50 };
    container.firstChild.getBoundingClientRect = () => behind;
    const editor = {
      zoom: 1,
      canvas_x: 30,
      canvas_y: 20,
      container,
      precanvas: { style: {} },
    };
    const view = visibleStep(editor);

    view.show(2);
    expect(editor.canvas_x).not.toBe(30);
    view.back();
    expect([editor.canvas_x, editor.canvas_y]).toEqual([30, 20]);
    expect(editor.precanvas.style.transform).toBe(
      "translate(30px, 20px) scale(1)",
    );

    view.show(2);
    editor.canvas_x = 77;
    view.back();
    expect(editor.canvas_x).toBe(77);
  });

  it("brings a node to the middle, with the zoom that is there", () => {
    const container = document.createElement("div");
    container.innerHTML = '<div id="node-2"></div>';
    Object.defineProperty(container, "clientWidth", { value: 800 });
    Object.defineProperty(container, "clientHeight", { value: 600 });
    const node = container.firstChild;
    const place = {
      offsetLeft: 1000,
      offsetTop: 200,
      offsetWidth: 200,
      offsetHeight: 100,
    };
    Object.entries(place).forEach(([key, value]) =>
      Object.defineProperty(node, key, { value }),
    );
    const editor = { zoom: 0.5, container, precanvas: { style: {} } };

    centerNode(editor, 2);

    expect(editor.precanvas.style.transform).toBe(
      "translate(-350px, 25px) scale(0.5)",
    );

    centerNode(editor, 9);
    expect(editor.canvas_x).toBe(-350);
  });

  it("fits the canvas around exported nodes", () => {
    document.body.innerHTML = '<div id="node-1"></div>';
    const nodeEl = document.getElementById("node-1");
    Object.defineProperty(nodeEl, "offsetWidth", { value: 200 });
    Object.defineProperty(nodeEl, "offsetHeight", { value: 80 });
    const container = document.createElement("div");
    Object.defineProperty(container, "clientWidth", { value: 800 });
    Object.defineProperty(container, "clientHeight", { value: 600 });
    const editor = {
      zoom_min: 0.2,
      zoom_max: 1.6,
      container,
      precanvas: { style: {} },
      dispatch: vi.fn(),
      export: () => ({
        drawflow: { Home: { data: { 1: { id: 1, pos_x: 100, pos_y: 50 } } } },
      }),
    };

    fitView(editor);

    expect(editor.zoom).toBeGreaterThan(0);
    expect(editor.precanvas.style.transform).toContain("scale");
    expect(editor.dispatch).toHaveBeenCalledWith("zoom", editor.zoom);
  });

  const flowOf = (...places) => {
    const container = document.createElement("div");
    Object.defineProperty(container, "clientWidth", { value: 1000 });
    Object.defineProperty(container, "clientHeight", { value: 600 });
    const data = places.map((pos_x, id) => [id, { id, pos_x, pos_y: 100 }]);
    return {
      zoom_min: 0.5,
      zoom_max: 1.6,
      container,
      precanvas: { style: {} },
      dispatch: vi.fn(),
      export: () => ({
        drawflow: { Home: { data: Object.fromEntries(data) } },
      }),
    };
  };

  it("opens a small flow in its real size", () => {
    const editor = flowOf(0, 300);
    openView(editor);
    expect(editor.zoom).toBe(1);
  });

  it("opens a flow that is too large at its first step", () => {
    const editor = flowOf(500, 9000);
    openView(editor);
    expect(editor.zoom).toBe(0.6);
    // The canvas shrinks around its middle, which is at 500
    const onScreen = (x) => editor.canvas_x + 500 + (x - 500) * editor.zoom;
    expect(onScreen(500)).toBeCloseTo(80 * editor.zoom);
  });
});
