/**
 * @file LiveView hook that owns the visual flow canvas and execution overlay.
 */
import Drawflow from "../../vendor/drawflow.min.js";
import {
  drawflowToBlackboex,
  blackboexToDrawflow,
} from "../lib/flow/drawflow_converter";
import {
  applyExecutionHighlights,
  buildExecutionDataNodeHtml,
  destroyExecutionCodeMirrorViews,
  mountExecutionCodeMirrorViews,
} from "../lib/flow/execution_view";
import {
  buildNodeHTML,
  countOutputs,
  nodeConfig,
  updateAllOutputLabels,
  updateConditionLabel,
  updateOutputLabels,
} from "../lib/flow/node_catalog";
import {
  autoLayout,
  centerNode,
  fitView,
  openView,
  showNode,
  visibleStep,
  updateZoomLabel,
} from "../lib/flow/drawflow_layout";
import {
  createNodeFromDrop,
  createNextNode,
  loadDrawflowDefinition,
  setSidebarDragData,
} from "../lib/flow/drawflow_interactions";
import { wireDrawflowToolbar } from "../lib/flow/drawflow_toolbar";
import { guardUnsaved } from "../lib/browser/leaving";

// `n3` in a definition is `3` on the canvas
const drawflowId = (id) => String(id).replace(/^n/, "");

/**
 * Drawflow canvas hook for the flow editor.
 *
 * The hook imports server definitions, sends node selection and serialized
 * BlackboexFlow definitions back to LiveView, manages toolbar/drop/sidebar DOM
 * listeners, protects unsaved canvas edits before AI replacement, and swaps the
 * editable graph for a read-only execution view with CodeMirror JSON previews.
 */
const DrawflowEditor = {
  /**
   * Starts Drawflow, loads the server definition, and wires canvas, toolbar,
   * sidebar drag/drop, export, execution, and AI reload events.
   * @returns {void}
   */
  mounted() {
    this._cleanups = [];
    this._timeouts = new Set();
    this._frames = new Set();
    this._destroyed = false;

    this.editor = new Drawflow(this.el);
    this.editor.reroute = true;
    this.editor.curvature = 0.5;
    this.editor.reroute_curvature_start_end = 0.5;
    this.editor.reroute_curvature = 0.5;
    this.editor.start();

    // ── Canvas toolbar ──────────────────────────────────────────────────
    // Bind to server-rendered toolbar (sibling of #drawflow-canvas)
    const toolbar = document.getElementById("df-canvas-toolbar");
    this._toolbar = toolbar;
    this.addCleanup(
      wireDrawflowToolbar({
        editor: this.editor,
        toolbar,
        autoLayout: (editor) => {
          autoLayout(editor);
          markDirty();
        },
        fitView,
        updateZoomLabel,
        requestFrame: (callback) => this.scheduleFrame(callback),
      }),
    );

    // Load existing definition (BlackboexFlow format from server)
    loadDrawflowDefinition(
      this.editor,
      this.el.dataset.definition,
      buildNodeHTML,
    );

    // Render output labels on condition nodes after import
    this.scheduleTimeout(() => updateAllOutputLabels(this.editor), 100);
    this.scheduleFrame(() => openView(this.editor));

    // ── Node selection → push to LiveView for properties drawer ──
    // Dirty flag — set by every mutation event Drawflow emits, cleared when
    // the server confirms a save or when we just imported a fresh definition
    // (e.g. on initial mount or after an AI agent run the user accepted).
    this._dataChanged = false;
    this.addCleanup(guardUnsaved(() => this._dataChanged));
    // The server hears it too: it shows that there is something to save
    const setDirty = (unsaved) => {
      if (this._dataChanged === unsaved) return;
      this._dataChanged = unsaved;
      this.pushEvent("canvas_changed", { unsaved });
    };
    const markDirty = () => setDirty(true);

    // After a lost connection, the page is new for the server and the canvas is not
    this.handleEvent("editor_opened", () => {
      if (this._dataChanged)
        this.pushEvent("canvas_changed", { unsaved: true });
    });
    this.addEditorListener("nodeCreated", (nodeId) => {
      markDirty();
      this.scheduleFrame(() => updateOutputLabels(this.editor, nodeId));
    });
    this.addEditorListener("nodeRemoved", markDirty);
    this.addEditorListener("nodeMoved", markDirty);
    this.addEditorListener("connectionCreated", markDirty);
    this.addEditorListener("connectionRemoved", markDirty);

    // The canvas changes the step before the field of the panel loses the focus. What the person
    // wrote goes first, or it would go to the other step
    const finishTyping = () => document.activeElement?.blur();

    this.addEditorListener("nodeSelected", (nodeId) => {
      finishTyping();
      this._selected = nodeId;
      const node = this.editor.getNodeFromId(nodeId);
      if (node) {
        this.pushEvent("node_selected", {
          id: String(nodeId),
          type: node.class,
          data: node.data || {},
          // The panel says what the step receives, which depends on the others
          definition: currentDefinition(),
        });
      }
    });

    this.addEditorListener("nodeUnselected", () => {
      finishTyping();
      this._selected = null;
      this.pushEvent("node_deselected", {});
    });

    // When a node is removed, close the drawer
    this.addEditorListener("nodeRemoved", () => {
      this.pushEvent("node_deselected", {});
    });

    // ── Server pushes updated data back to a node ──
    this.handleEvent("set_node_data", ({ id, data }) => {
      // getNodeFromId returns a deep clone (JSON.parse/stringify), so we must
      // write directly into the internal store to actually mutate Drawflow state.
      const module = this.editor.getModuleFromNodeId(id);
      const internalNode = this.editor.drawflow.drawflow[module]?.data[id];
      if (internalNode) {
        internalNode.data = { ...internalNode.data, ...data };
        markDirty();

        // Update the node label when name changes
        const cfg = nodeConfig[internalNode.class] || {};
        const labelEl = document.querySelector(`#node-${id} .df-node-label`);
        if (labelEl) {
          labelEl.textContent =
            internalNode.data.name || cfg.label || internalNode.class;
        }

        // Update output labels if branch_labels changed
        if (data.branch_labels) {
          updateOutputLabels(this.editor, id);
        }
      }
    });

    // The panels that open next to the canvas must not cover the node in focus. When the
    // person moves the canvas, it is theirs again
    const view = visibleStep(this.editor);
    if (typeof ResizeObserver !== "undefined") {
      const observer = new ResizeObserver(() => {
        if (this._focused) centerNode(this.editor, this._focused);
        else if (this._selected) view.show(this._selected);
      });
      observer.observe(this.el);
      this.addCleanup(() => observer.disconnect());
    }
    ["pointerdown", "wheel"].forEach((event) =>
      this.addDomListener(this.el, event, () => (this._focused = null), {
        passive: true,
      }),
    );

    // While the canvas shows an execution, the flow is in this backup
    let execOriginalData = null;

    // ── Condition node +/- buttons ──
    this.addDomListener(this.el, "click", (e) => {
      if (execOriginalData) return;
      const addBtn = e.target.closest(".df-btn-add-output");
      const removeBtn = e.target.closest(".df-btn-remove-output");

      if (addBtn || removeBtn) {
        e.stopPropagation();
        const nodeEl = e.target.closest(".drawflow-node");
        if (!nodeEl) return;
        const nodeId = nodeEl.id.replace("node-", "");

        if (addBtn) {
          this.editor.addNodeOutput(nodeId);
          markDirty();
          updateConditionLabel(this.editor, nodeId);
          updateOutputLabels(this.editor, nodeId);
        }

        if (removeBtn) {
          const outputs = countOutputs(this.editor, nodeId);
          if (outputs > 1) {
            this.editor.removeNodeOutput(nodeId, `output_${outputs}`);
            markDirty();
            updateConditionLabel(this.editor, nodeId);
            updateOutputLabels(this.editor, nodeId);
          }
        }
      }
    });

    // As a click does: its panel opens
    const selectStep = (id) => {
      const el = this.el.querySelector(`#node-${id}`);
      if (!el) return false;
      this.el
        .querySelectorAll(".drawflow-node.selected")
        .forEach((node) => node.classList.remove("selected"));
      el.classList.add("selected");
      this.editor.node_selected = el;
      this.editor.ele_selected = el;
      this.editor.dispatch("nodeSelected", String(id));
      return true;
    };

    // On a phone the panel covers the steps, so it waits for a tap on the new one
    const openNew = (id) => {
      if (!window.matchMedia?.("(max-width: 767px)").matches) selectStep(id);
    };

    // ── Drag-drop from sidebar ──
    this.addDomListener(this.el, "drop", (e) => {
      if (execOriginalData) return;
      const id = createNodeFromDrop(this.editor, e, buildNodeHTML);
      if (id !== null) openNew(id);
    });

    this.addDomListener(this.el, "dragover", (e) => {
      e.preventDefault();
    });

    // The steps of the sidebar are dragged, or chosen with a click, a tap or the keyboard
    document.querySelectorAll("[data-palette-node]").forEach((el) => {
      const add = () => {
        if (execOriginalData) return;
        const id = createNextNode(this.editor, el, buildNodeHTML);
        showNode(this.editor, id);
        openNew(id);
      };
      this.addDomListener(el, "dragstart", (e) => {
        setSidebarDragData(el, e);
      });
      this.addDomListener(el, "click", add);
      this.addDomListener(el, "keydown", (e) => {
        if (e.key !== "Enter" && e.key !== " ") return;
        e.preventDefault();
        add();
      });
    });

    // ── Save/load events ──
    const currentDefinition = () =>
      drawflowToBlackboex(execOriginalData || this.editor.export());

    this.handleEvent("export_definition", () => {
      this.pushEvent("save_definition", { definition: currentDefinition() });
    });

    this.handleEvent("export_step_test", () => {
      this.pushEvent("test_step", { definition: currentDefinition() });
    });

    this.handleEvent("unselect_node", () => {
      this.editor.node_selected?.classList.remove("selected");
      this.editor.node_selected = null;
      this.editor.ele_selected = null;
      this._selected = null;
      view.back();
    });

    // Selects a node as a click does, and brings it to the middle of the canvas
    this.handleEvent("select_node", ({ id }) => {
      // An execution view that is closing puts the flow back first
      this.scheduleTimeout(() => {
        if (!selectStep(drawflowId(id))) return;
        this.focusNode(id);
      }, 50);
    });

    this.handleEvent("definition_saved", () => setDirty(false));

    // JSON preview modal — show BlackboexFlow format
    this.handleEvent("export_json_preview", () => {
      this.pushEvent("show_json_preview", { definition: currentDefinition() });
    });

    // ── Execution view ───────────────────────────────────────────────────────
    let execCmViews = [];

    // Zoom + pan the canvas so all nodes fit in the viewport with padding.
    const clearExecView = () => {
      destroyExecutionCodeMirrorViews(execCmViews);
      execCmViews = [];
      if (execOriginalData) {
        this.editor.clear();
        this.editor.import(execOriginalData);
        execOriginalData = null;
        this.editor.editor_mode = "edit";
        updateAllOutputLabels(this.editor);
        this.scheduleFrame(() => openView(this.editor));
      }
    };
    this.addCleanup(() => destroyExecutionCodeMirrorViews(execCmViews));

    this.handleEvent("load_execution_view", ({ definition, nodes }) => {
      if (!definition || !nodes || nodes.length === 0) return;

      // ── Phase 1: backup original graph ────────────────────────────────────
      clearExecView();
      execOriginalData = JSON.parse(JSON.stringify(this.editor.export()));
      // What the canvas shows now is the past: nobody can change it
      this.editor.editor_mode = "fixed";

      // ── Phase 2: build HTML for exec_data nodes, then convert & import ────
      const execHtmlBuilder = (type, outputs, data) => {
        if (type === "exec_data") {
          return buildExecutionDataNodeHtml(data, data.source_node || "");
        }
        return buildNodeHTML(type, outputs, data);
      };

      const drawflowData = blackboexToDrawflow(definition, execHtmlBuilder);
      this.editor.clear();
      this.editor.import(drawflowData);

      // Let Drawflow render the DOM so dagre can measure real node sizes
      this.scheduleFrame(() => {
        if (this._destroyed) return;
        autoLayout(this.editor, { nodesep: 80, ranksep: 180 });
        openView(this.editor);

        // Recalculate SVG connection paths — Drawflow needs a frame after
        // import to measure actual port positions in the DOM (issue #914)
        const ed = this.editor;
        this.scheduleTimeout(() => {
          if (this._destroyed) return;
          const homeData = ed.export().drawflow[ed.module].data;
          Object.keys(homeData).forEach((id) =>
            ed.updateConnectionNodes(`node-${id}`),
          );
        }, 100);

        // ── Phase 4: post-render — CodeMirror + highlights ─────────────────
        // Mount CodeMirror instances (after layout so nodes are in final position)
        execCmViews = mountExecutionCodeMirrorViews();

        // Apply status highlight + pill on original executed nodes
        applyExecutionHighlights(nodes);

        // A person opens a failure to see where it failed
        const failed = nodes.find((node) => node.status === "failed");
        if (failed) this.focusNode(failed.id);
      });
    });

    this.handleEvent("clear_execution_view", () => {
      clearExecView();
    });

    // In an execution, a step opens in the history and its data opens beside the canvas
    this.addDomListener(this.el, "click", (event) => {
      if (!execOriginalData) return;
      const nodeId = event.target.closest(".drawflow-node")?.id.slice(5);
      const node = nodeId && this.editor.getNodeFromId(nodeId);
      if (!node) return;

      if (node.class === "df-exec-data-node") {
        this.pushEvent("node_selected", {
          id: nodeId,
          type: node.class,
          data: node.data || {},
        });
      } else {
        this.pushEvent("open_exec_node", { "node-id": `n${nodeId}` });
      }
    });

    // ── Flow AI Agent: replace canvas with LLM-generated definition ──────────
    this.handleEvent("flow_chat:reload_definition", ({ definition }) => {
      if (!definition || !Array.isArray(definition.nodes)) return;

      // Guard against silently wiping out in-flight user edits. `dataChanged`
      // is toggled on by the change handlers (node moves, edge creates,
      // property updates) and cleared on explicit save. If the user has
      // pending changes, ask before replacing. They can still cancel.
      if (this._dataChanged) {
        const proceed = window.confirm(
          "You have unsaved canvas changes. " +
            "Applying the agent response will overwrite them. Continue?",
        );
        if (!proceed) return;
      }

      // The new flow also takes the place of an execution that is on the canvas
      if (execOriginalData) clearExecView();

      const drawflowData = blackboexToDrawflow(definition, buildNodeHTML);
      this.editor.clear();
      this.editor.import(drawflowData);
      setDirty(false);

      // Drawflow needs a frame after import to measure actual port positions in
      // the DOM before connection SVG paths render correctly (issue #914).
      this.scheduleFrame(() => {
        if (this._destroyed) return;
        const ed = this.editor;
        openView(ed);
        this.scheduleTimeout(() => {
          if (this._destroyed) return;
          const homeData = ed.export().drawflow[ed.module].data;
          Object.keys(homeData).forEach((id) =>
            ed.updateConnectionNodes(`node-${id}`),
          );
          updateAllOutputLabels(ed);
        }, 100);
      });
    });

    // Marks the steps that a proposal changes. An empty list removes the marks
    this.handleEvent("highlight_changes", ({ nodes }) => {
      this.scheduleTimeout(() => {
        this.el
          .querySelectorAll("[data-change]")
          .forEach((el) => el.removeAttribute("data-change"));

        nodes.forEach(({ id, change }) => {
          this.el
            .querySelector(`#node-${drawflowId(id)}`)
            ?.setAttribute("data-change", change);
        });
        if (nodes.length > 0) this.focusNode(nodes[0].id);
      }, 50);
    });

    // This code loads after the page, so the server says again what to show
    this.pushEvent("canvas_opened", {});
  },

  /**
   * Cancels pending async work, removes listeners, destroys execution editors,
   * and clears the Drawflow instance.
   * @returns {void}
   */
  destroyed() {
    this._destroyed = true;
    this.cleanupResources();
    if (this.editor) {
      this.editor.clear();
      this.editor = null;
    }
  },

  /**
   * Brings a node to the middle of the canvas and keeps it there while panels open.
   * @param {string} id - Node id of the definition.
   * @returns {void}
   */
  focusNode(id) {
    this._focused = drawflowId(id);
    centerNode(this.editor, this._focused);
  },

  /**
   * Registers a cleanup callback to run in reverse order on destroy.
   * @param {Function | undefined} cleanup - Resource cleanup callback.
   * @returns {void}
   */
  addCleanup(cleanup) {
    if (typeof cleanup === "function") this._cleanups.push(cleanup);
  },

  /**
   * Adds a DOM listener and records its matching cleanup callback for hook cleanup.
   * @param {EventTarget | null | undefined} target - DOM target.
   * @param {string} event - Event name.
   * @param {EventListener} handler - Listener callback.
   * @param {AddEventListenerOptions | boolean | undefined} options - Listener options.
   * @returns {void}
   */
  addDomListener(target, event, handler, options) {
    if (!target) return;
    target.addEventListener(event, handler, options);
    this.addCleanup(() => target.removeEventListener(event, handler, options));
  },

  /**
   * Adds a Drawflow listener and records its cleanup callback when the vendor API exposes one.
   * @param {string} event - Drawflow event name.
   * @param {Function} handler - Drawflow event handler.
   * @returns {void}
   */
  addEditorListener(event, handler) {
    this.editor.on(event, handler);
    this.addCleanup(() => {
      if (this.editor?.removeListener)
        this.editor.removeListener(event, handler);
    });
  },

  /**
   * Schedules a timeout that is automatically cancelled if the hook is destroyed.
   * @param {Function} callback - Function to run after the delay.
   * @param {number} delay - Delay in milliseconds.
   * @returns {number} Timeout id.
   */
  scheduleTimeout(callback, delay) {
    const id = setTimeout(() => {
      this._timeouts.delete(id);
      callback();
    }, delay);
    this._timeouts.add(id);
    return id;
  },

  /**
   * Schedules an animation frame that is automatically cancelled on destroy.
   * @param {Function} callback - Function to run in the next animation frame.
   * @returns {number} Animation frame id.
   */
  scheduleFrame(callback) {
    const id = requestAnimationFrame(() => {
      this._frames.delete(id);
      callback();
    });
    this._frames.add(id);
    return id;
  },

  /**
   * Cancels timers/frames and runs all registered listener cleanup callbacks.
   * @returns {void}
   */
  cleanupResources() {
    this._timeouts.forEach((id) => clearTimeout(id));
    this._timeouts.clear();
    this._frames.forEach((id) => cancelAnimationFrame(id));
    this._frames.clear();
    this._cleanups
      .splice(0)
      .reverse()
      .forEach((cleanup) => cleanup());
  },
};

/**
 * Flow canvas hook registered as `DrawflowEditor`.
 */
export default DrawflowEditor;
