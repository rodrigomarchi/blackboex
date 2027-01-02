/**
 * @file Visual catalog and DOM helpers for Drawflow node rendering.
 */

/**
 * Visual metadata for every node type on the canvas. The icons are the ones of the sidebar
 * (`EditHelpers.node_types/0`), and a test keeps them the same.
 */
export const nodeConfig = {
  start: {
    color: "#10b981",
    icon: "hero-play",
    label: "Start",
  },
  elixir_code: {
    color: "#8b5cf6",
    icon: "hero-code-bracket",
    label: "Elixir Code",
  },
  condition: {
    color: "#3b82f6",
    icon: "hero-arrows-right-left",
    label: "Condition",
  },
  ai: {
    color: "#d946ef",
    icon: "hero-sparkles",
    label: "AI",
  },
  table: {
    color: "#0d9488",
    icon: "hero-table-cells",
    label: "Table",
  },
  knowledge: {
    color: "#d97706",
    icon: "hero-book-open",
    label: "Documents",
  },
  approval: {
    color: "#0ea5e9",
    icon: "hero-hand-raised",
    label: "Approval",
    outputs: ["Approved", "Rejected"],
  },
  end: {
    color: "#6b7280",
    icon: "hero-stop",
    label: "End",
  },
  http_request: {
    color: "#f97316",
    icon: "hero-globe-alt",
    label: "HTTP Request",
  },
  delay: {
    color: "#eab308",
    icon: "hero-clock",
    label: "Delay",
  },
  sub_flow: {
    color: "#6366f1",
    icon: "hero-squares-2x2",
    label: "Sub-Flow",
  },
  for_each: {
    color: "#14b8a6",
    icon: "hero-arrow-path-rounded-square",
    label: "For Each",
  },
  webhook_wait: {
    color: "#ec4899",
    icon: "hero-bell-alert",
    label: "Webhook Wait",
  },
  fail: {
    color: "#ef4444",
    icon: "hero-x-circle",
    label: "Fail",
  },
  debug: {
    color: "#a855f7",
    icon: "hero-bug-ant",
    label: "Debug",
  },
};

/**
 * Counts output ports for a Drawflow node.
 * @param {{getNodeFromId: (nodeId: string | number) => {outputs: object} | null}} editor - Drawflow editor API.
 * @param {string | number} nodeId - Drawflow internal node id.
 * @returns {number} Number of output ports, or 0 when the node is missing.
 */
export function countOutputs(editor, nodeId) {
  const node = editor.getNodeFromId(nodeId);
  return node ? Object.keys(node.outputs).length : 0;
}

function escapeAttr(value) {
  return String(value)
    .replace(/&/g, "&amp;")
    .replace(/"/g, "&quot;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;");
}

/**
 * Renders the HTML body Drawflow stores for a node.
 *
 * Condition nodes include branch add/remove controls and a branch count badge.
 * Unknown node types intentionally fall back to simple labeled HTML so old or
 * experimental persisted flows remain visible instead of crashing the editor.
 *
 * @param {string} type - Flow node type.
 * @param {number} outputs - Current output count used by condition controls.
 * @param {{name?: string} | undefined} data - Node data with an optional display name.
 * @returns {string} Drawflow node HTML.
 */
export function buildNodeHTML(type, outputs, data) {
  const cfg = nodeConfig[type];
  const safeType = escapeAttr(type);
  if (!cfg) {
    return `<div class="df-node" data-testid="flow-canvas-node" data-node-type="${safeType}"><strong>${safeType}</strong></div>`;
  }

  const name = (data && data.name) || cfg.label;

  const controls =
    type === "condition"
      ? `<div class="df-node-controls">
        <button class="df-btn df-btn-remove-output" title="Remove branch">−</button>
        <span class="df-branch-count">${outputs}</span>
        <button class="df-btn df-btn-add-output" title="Add branch">+</button>
      </div>`
      : "";

  return `<div class="df-node" data-testid="flow-canvas-node" data-node-type="${safeType}" style="--node-color: ${cfg.color}">
    <div class="df-node-header">
      <div class="df-node-icon-wrap" style="background: ${cfg.color}15; color: ${cfg.color}">
        <span class="df-node-icon ${cfg.icon}"></span>
      </div>
      <div class="df-node-text">
        <div class="df-node-label">${escapeAttr(name)}</div>
      </div>
    </div>
    ${controls}
  </div>`;
}

/**
 * Rebuilds the labels next to the output ports of a node with branches.
 *
 * A node type with `outputs` in the catalog has fixed labels. In a condition, branch labels are stored on node data as zero-based string keys. Existing
 * label elements are removed first because Drawflow can preserve port DOM
 * between updates.
 *
 * @param {object} editor - Drawflow editor API.
 * @param {string | number} nodeId - Drawflow internal node id.
 * @returns {void}
 */
export function updateOutputLabels(editor, nodeId) {
  const node = editor.getNodeFromId(nodeId);
  const fixedLabels = node && nodeConfig[node.class]?.outputs;
  if (!node || (node.class !== "condition" && !fixedLabels)) return;

  const el = document.querySelector(`#node-${nodeId}`);
  if (!el) return;

  const branchLabels = (node.data && node.data.branch_labels) || {};
  const outputs = el.querySelectorAll(".output");

  outputs.forEach((output, index) => {
    // Remove existing label if any
    const existing = output.querySelector(".df-output-label");
    if (existing) existing.remove();

    const label = branchLabels[String(index)];
    const text =
      fixedLabels?.[index] ?? (label ? `${index}: ${label}` : String(index));

    const labelEl = document.createElement("span");
    labelEl.className = "df-output-label";
    labelEl.textContent = text;
    output.appendChild(labelEl);
  });
}

/**
 * Refreshes condition branch labels for every node in the Home module.
 * @param {{export: Function}} editor - Drawflow editor API.
 * @returns {void}
 */
export function updateAllOutputLabels(editor) {
  const data = editor.export();
  const homeModule = data.drawflow?.Home?.data;
  if (!homeModule) return;
  for (const nodeId of Object.keys(homeModule)) {
    updateOutputLabels(editor, nodeId);
  }
}

/**
 * Updates visible condition branch count controls after port count changes.
 * @param {object} editor - Drawflow editor API.
 * @param {string | number} nodeId - Drawflow internal node id.
 * @returns {void}
 */
export function updateConditionLabel(editor, nodeId) {
  const count = countOutputs(editor, nodeId);
  const el = document.querySelector(`#node-${nodeId}`);
  if (!el) return;

  const subtitle = el.querySelector(".df-node-subtitle");
  if (subtitle) subtitle.textContent = `${count} branches`;

  const badge = el.querySelector(".df-branch-count");
  if (badge) badge.textContent = count;
}
