/**
 * @file Verifies the DrawflowEditor LiveView hook lifecycle and export bridge.
 *
 * Uses a fake Drawflow class to cover mounting without the optional toolbar,
 * dirty-state listener registration, cleanup of vendor listeners and scheduled
 * work on teardown, the marks of a proposal, the view of an execution, which
 * never becomes the flow, and conversion/export through the `save_definition`
 * LiveView event.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { cleanupDOM, mountHook, simulateEvent } from "../helpers/hook_helper";

const drawflowMock = vi.hoisted(() => {
  const instances = [];

  class FakeDrawflow {
    constructor(el) {
      this.el = el;
      this.container = el;
      this.events = {};
      this.precanvas = document.createElement("div");
      this.canvas_x = 0;
      this.canvas_y = 0;
      this.zoom = 1;
      this.module = "Home";
      this.drawflow = { drawflow: { Home: { data: {} } } };
      this.start = vi.fn(() => el.appendChild(this.precanvas));
      this.clear = vi.fn(() => {
        this.drawflow = { drawflow: { Home: { data: {} } } };
      });
      this.import = vi.fn((data) => {
        this.drawflow = data;
      });
      this.export = vi.fn(() => this.drawflow);
      this.addNodeOutput = vi.fn();
      this.removeNodeOutput = vi.fn();
      instances.push(this);
    }

    on(event, handler) {
      if (!this.events[event]) this.events[event] = [];
      this.events[event].push(handler);
    }

    removeListener(event, handler) {
      this.events[event] = (this.events[event] || []).filter(
        (registered) => registered !== handler,
      );
    }

    dispatch(event, payload) {
      (this.events[event] || []).forEach((handler) => handler(payload));
    }

    getNodeFromId() {
      return null;
    }

    getModuleFromNodeId() {
      return "Home";
    }
  }

  return { FakeDrawflow, instances };
});

vi.mock("../../vendor/drawflow.min.js", () => ({
  default: drawflowMock.FakeDrawflow,
}));

const { default: DrawflowEditor } =
  await import("../../js/hooks/drawflow_editor");

describe("DrawflowEditor hook", () => {
  beforeEach(() => {
    vi.useFakeTimers();
    globalThis.requestAnimationFrame = vi.fn((callback) =>
      setTimeout(callback, 0),
    );
    globalThis.cancelAnimationFrame = vi.fn((id) => clearTimeout(id));
  });

  afterEach(() => {
    vi.useRealTimers();
    cleanupDOM();
    drawflowMock.instances.length = 0;
  });

  it("mounts without the optional toolbar", () => {
    const hook = mountHook(DrawflowEditor);

    expect(drawflowMock.instances[0].start).toHaveBeenCalledOnce();

    hook.destroyed();
  });

  it("removes editor listeners and clears scheduled work on teardown", () => {
    const hook = mountHook(DrawflowEditor);
    const editor = drawflowMock.instances[0];

    editor.dispatch("nodeCreated", "1");
    expect(hook._dataChanged).toBe(true);

    hook.destroyed();
    vi.advanceTimersByTime(100);

    expect(editor.events.nodeCreated).toHaveLength(0);
    expect(editor.clear).toHaveBeenCalledOnce();
    expect(hook.editor).toBeNull();
  });

  it("says to the server when there is something to save, and when there is no more", () => {
    const hook = mountHook(DrawflowEditor);
    const [editor] = drawflowMock.instances;
    editor.drawflow.drawflow.Home.data[1] = { id: 1, class: "start", data: {} };

    // A change in the panel of a step is a change of the flow
    simulateEvent(hook, "set_node_data", { id: 1, data: { name: "Order" } });
    editor.dispatch("nodeMoved", 1);

    const changes = hook.pushEvent.mock.calls.filter(
      ([event]) => event === "canvas_changed",
    );
    expect(changes).toHaveLength(1);
    expect(hook.pushEvent).toHaveBeenLastCalledWith("canvas_changed", {
      unsaved: true,
    });

    // The connection was lost, and the server starts again
    hook.pushEvent.mockClear();
    simulateEvent(hook, "editor_opened", {});
    expect(hook.pushEvent).toHaveBeenCalledTimes(1);

    simulateEvent(hook, "definition_saved", {});
    expect(hook.pushEvent).toHaveBeenLastCalledWith("canvas_changed", {
      unsaved: false,
    });

    hook.destroyed();
  });

  it("exports definitions through LiveView events", () => {
    const hook = mountHook(DrawflowEditor);

    simulateEvent(hook, "export_definition", {});

    expect(hook.pushEvent).toHaveBeenCalledWith("save_definition", {
      definition: { version: "1.0", nodes: [], edges: [] },
    });

    hook.destroyed();
  });

  it("finishes what the person writes before it goes to another step", () => {
    const hook = mountHook(DrawflowEditor);
    const [editor] = drawflowMock.instances;
    editor.getNodeFromId = () => ({ class: "end", data: {} });
    const field = document.createElement("input");
    document.body.append(field);
    field.addEventListener("blur", () => hook.pushEvent("update_node_data"));

    const events = () => hook.pushEvent.mock.calls.map(([event]) => event);
    hook.pushEvent.mockClear();
    field.focus();
    editor.dispatch("nodeSelected", 4);
    expect(events()).toEqual(["update_node_data", "node_selected"]);

    hook.pushEvent.mockClear();
    field.focus();
    editor.dispatch("nodeUnselected", true);
    expect(events()).toEqual(["update_node_data", "node_deselected"]);

    field.remove();
    hook.destroyed();
  });

  it("sends the connections with the step that a person selects", () => {
    const hook = mountHook(DrawflowEditor);
    const [editor] = drawflowMock.instances;
    editor.getNodeFromId = () => ({ class: "end", data: { name: "End" } });

    editor.dispatch("nodeSelected", 4);

    expect(hook.pushEvent).toHaveBeenLastCalledWith("node_selected", {
      id: "4",
      type: "end",
      data: { name: "End" },
      definition: { version: "1.0", nodes: [], edges: [] },
    });

    hook.destroyed();
  });

  it("says to the server that it is ready, because it loads after the page", () => {
    const hook = mountHook(DrawflowEditor);
    expect(hook.pushEvent).toHaveBeenLastCalledWith("canvas_opened", {});
    hook.destroyed();
  });

  it("marks the steps that a proposal changes, and removes the marks", () => {
    const hook = mountHook(DrawflowEditor, {
      html: '<div id="node-1"></div><div id="node-2"></div>',
    });
    const marks = () =>
      [...hook.el.querySelectorAll("[data-change]")].map((el) => [
        el.id,
        el.dataset.change,
      ]);

    simulateEvent(hook, "highlight_changes", {
      nodes: [{ id: "n2", change: "changed" }],
    });
    vi.advanceTimersByTime(100);
    expect(marks()).toEqual([["node-2", "changed"]]);

    simulateEvent(hook, "highlight_changes", { nodes: [] });
    vi.advanceTimersByTime(100);
    expect(marks()).toEqual([]);

    hook.destroyed();
  });

  it("selects a step that the server asks for", () => {
    const hook = mountHook(DrawflowEditor, {
      html: '<div id="node-1" class="drawflow-node selected"></div><div id="node-2" class="drawflow-node"></div>',
    });
    const selected = vi.fn();
    drawflowMock.instances[0].on("nodeSelected", selected);

    simulateEvent(hook, "select_node", { id: "n2" });
    vi.advanceTimersByTime(100);

    expect(selected).toHaveBeenCalledOnce();
    expect(hook.el.querySelector(".selected").id).toBe("node-2");

    hook.destroyed();
  });

  it("forgets the step when its panel closes, so a click opens it again", () => {
    const hook = mountHook(DrawflowEditor, {
      html: '<div id="node-2" class="drawflow-node"></div>',
    });
    simulateEvent(hook, "select_node", { id: "n2" });
    vi.advanceTimersByTime(100);

    simulateEvent(hook, "unselect_node", {});

    expect(drawflowMock.instances[0].node_selected).toBeNull();
    expect(hook.el.querySelector(".selected")).toBeNull();
    hook.destroyed();
  });

  it("opens the panel of a step that a person adds, but not on a phone", () => {
    const item = document.createElement("div");
    item.setAttribute("data-palette-node", "");
    Object.assign(item.dataset, { nodeType: "delay", nodeOutputs: "1" });
    document.body.append(item);
    const hook = mountHook(DrawflowEditor);
    const editor = drawflowMock.instances[0];
    editor.container = hook.el;
    editor.addNode = vi.fn(() => {
      const node = document.createElement("div");
      node.id = "node-7";
      hook.el.append(node);
      return 7;
    });
    const selected = vi.fn();
    editor.on("nodeSelected", selected);

    vi.stubGlobal("matchMedia", () => ({ matches: true }));
    item.click();
    expect(editor.addNode).toHaveBeenCalled();
    expect(selected).not.toHaveBeenCalled();
    vi.unstubAllGlobals();

    item.click();
    expect(selected).toHaveBeenCalledWith("7");
    hook.destroyed();
    item.remove();
  });

  it("saves the flow, not the execution that the canvas shows", () => {
    const hook = mountHook(DrawflowEditor);
    const editor = drawflowMock.instances[0];
    const step = {
      id: "n1",
      type: "start",
      position: { x: 0, y: 0 },
      data: {},
    };

    simulateEvent(hook, "load_execution_view", {
      definition: { version: "1.0", nodes: [step], edges: [] },
      nodes: [{ id: "n1", status: "failed", duration_ms: 1 }],
    });
    expect(editor.editor_mode).toBe("fixed");

    simulateEvent(hook, "export_definition", {});
    expect(hook.pushEvent).toHaveBeenLastCalledWith("save_definition", {
      definition: { version: "1.0", nodes: [], edges: [] },
    });

    // An answer of the AI ends the view of the execution
    simulateEvent(hook, "flow_chat:reload_definition", {
      definition: { version: "1.0", nodes: [step], edges: [] },
    });
    simulateEvent(hook, "export_step_test", {});
    const [name, { definition }] = hook.pushEvent.mock.lastCall;
    expect(name).toBe("test_step");
    expect(definition.nodes.map((node) => node.id)).toEqual(["n1"]);
    expect(editor.editor_mode).toBe("edit");

    hook.destroyed();
  });
});
