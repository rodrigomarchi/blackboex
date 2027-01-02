# Flow Editor Components — AGENTS.md

Function components for the flow editor (`/flows/:id/edit`).
All use `use BlackboexWeb, :html`. Events bubble to the parent `FlowLive.Edit` LiveView.

## Component Catalog

| File | Component | Description | Lines |
|------|-----------|-------------|-------|
| `flow_header.ex` | `flow_header/1` | The `<.thing_header>` of the editor: if the flow is active, what opens each panel, Save, Run and Activate (both save first). The labels of the buttons never change, or they would move under the mouse. The menu More has Copy, JSON, Pause and the guide | ~130 |
| `node_palette.ex` | `node_palette/1` | Sidebar for adding steps to the canvas: drag, click, tap or keyboard. Shows the names on wide screens. A click connects the step to the selected one | ~30 |
| `properties_drawer.ex` | `properties_drawer/1` | Side panel shell for node configuration (imports NodeProperties) | ~75 |
| `step_entries.ex` | `step_entries/1` | What a step receives when more than one step comes to it (`entries`) | ~55 |
| `start_hint.ex` | `start_hint/1` | Says that `{{state.start.name}}` is what started the flow, in the panels with texts | ~20 |
| `node_properties.ex` | `node_properties/1` | 16 pattern-matched clauses rendering type-specific property forms. Also defines `prop_field/1`, `prop_select/1`, `prop_duration/1`, `properties_tabs/1` | ~1350 |
| `table_properties.ex` | `table_properties/1` | What a table node does: table, operation, conditions and values | ~240 |
| `knowledge_properties.ex` | `knowledge_properties/1` | Which documents a node searches, and what it asks | ~95 |
| `json_preview_modal.ex` | `json_preview_modal/1` | Modal with CodeEditor hook showing formatted JSON definition | ~75 |
| `transfer_plan.ex` | `transfer_route/1`, `transfer_plan/1`, `package_contents/1` | What a flow takes to another project or to a file: what is new, what changes (`flow_changes`) and what is missing | ~300 |
| `automation_drawer.ex` | `automation_drawer/1` | The form, the chat, the schedules, and the address and secret of the flow, and the flow that runs when it fails | ~140 |
| `run_drawer.ex` | `run_drawer/1` | Runs a flow by hand, with `input_fields` in a form | ~75 |
| `input_fields.ex` | `input_fields/1` | The input of a flow as fields, or as JSON when the Start step has none. Also in quality and schedules, with `BlackboexWeb.FlowInput` | ~75 |
| `executions_drawer.ex` | `executions_drawer/1` | Drawer for execution history (filter by status, pages), selected execution details, its steps, and execution errors. One that waits for a webhook shows the event, until when, and the address that continues it. `related` links it to the run of the flow around it and of the flows inside its steps. Needs `flow` | ~250 |
| `quality.ex` | `quality_score/1`, `quality_status/1`, `quality_change/1`, `check_icons/1`, `check_list/1`, `add_check/1`, `check_fields/1` | How good the answers are: the score and the runs before, how each case went, and the fields to write a check | ~320 |
| `repair_panel.ex` | `repair_panel/1` | In an execution: what failed, "Fix with AI", "Make a test" (`quality_path`), and the plan of a new run. Nothing for a test | ~125 |
| `step_test_drawer.ex` | `step_test_drawer/1` | Tests the selected step with the data of a past execution | ~200 |
| `versions_drawer.ex` | `versions_drawer/1` | Versions of the flow, what each one changed, and going back | ~190 |
| `review_drawer.ex` | `review_drawer/1` | What the AI proposes: what it says, the test of the fix, the examples that passed and the changes | ~225 |
| `flow_changes.ex` | `flow_changes/1`, `changes_summary/1` | The difference of two definitions, from `Flows.changes/2` | ~160 |
| `step_list.ex` | `step_list/1`, `step_icon/1` | Steps with their icon and what happens to each one | ~80 |
| `ai_steps.ex` | `ai_steps/1` | What an AI node did: texts, tools with their data, approvals, tokens and cost | ~125 |

## Size Exception

A click in the palette adds a step after the selected one: in the middle of the line when its exit is taken, or as
another branch when the new step has no exit (`createNextNode` in `assets/js/lib/flow/drawflow_interactions.js`).

`node_properties.ex` exceeds the 150-line component limit by design. It contains 16 clauses of the same function component, one per node type (start, elixir_code, condition, end, http_request, delay, sub_flow, for_each, webhook_wait, ai, table, knowledge, approval, fail, debug, fallback). Splitting into 16 files would harm discoverability without improving maintainability.

## Rules

- **Finding and repairing problems** — the events of `repair_panel`, `step_test_drawer`, `versions_drawer` and `review_drawer` live in `FlowLive.Debug`, a hook of the editor.
- **No socket access** — these are pure function components. Events use `phx-click`, `phx-blur`, `phx-change` which bubble to the parent LiveView.
- **No business logic** — rendering only. Schema manipulation, field parsing, and state variable extraction live in `FlowLive.EditHelpers`.
- **Hooks** — `phx-hook="CodeEditor"` and `phx-hook="DrawflowEditor"` bind to the LiveView process, not the component module. They work correctly in function components.
- **Drawers** — build them with `<.drawer>` (`shared/drawer.ex`), which has the header and the buttons.
- **Times** — `prop_duration/1` asks for an amount and a unit, and sends `update_node_duration`. The definition keeps milliseconds, and the person never reads them.
- **Names of steps** — `EditHelpers.step_name/1`, never the id. The errors of a save pass through `EditHelpers.refused_text/2`, and the ones of Activate through `cannot_activate_text/2`.
- **A change of a step** — through `change_data/2` of the editor, which marks the flow as not saved at once. The canvas says it later, and a click in Run or Activate would arrive before.
- **E2E selectors** — editor shells, action buttons, drawers, palette items, property fields, execution rows, and generated canvas nodes expose stable `data-testid` attributes for Playwright. Preserve these selectors when changing markup.
- **Property selects** — `prop_select/1` wraps the select in a small `phx-change` form with a real `name`; do not replace it with a bare select event, because conditional fields such as HTTP bearer token depend on the LiveView state update.
