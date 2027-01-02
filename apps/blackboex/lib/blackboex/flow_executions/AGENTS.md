# FlowExecutions — Execution records for flow runs

## Overview

`Blackboex.FlowExecutions` tracks every run of a Flow and each of its individual node executions. It is the runtime log: created when a flow is triggered, updated as nodes execute, and finalized when the flow completes, fails, or halts waiting for an external event. The context is a pure data layer — it does not run flows; `Blackboex.FlowExecutor` and `Blackboex.Workers.FlowExecutionWorker` call into it.

## Modules

### `Blackboex.FlowExecutions` (`lib/blackboex/flow_executions.ex`)
Public facade. All callers (workers, LiveViews, HTTP triggers) go through this module only — never import sub-modules directly.

### `Blackboex.FlowExecutions.FlowExecution` (`lib/blackboex/flow_executions/flow_execution.ex`)
Ecto schema representing a single flow run.

| Field | Type | Description |
|-------|------|-------------|
| `id` | `binary_id` | UUID primary key |
| `status` | `string` | State machine value (see below) |
| `input` | `map` | Trigger input payload |
| `output` | `map` | Final output after completion |
| `shared_state` | `map` | Mutable key-value store merged across nodes |
| `error` | `string` | Error message when status is `failed` |
| `definition` | `map` | The flow as it was when the execution started. Not loaded by default |
| `lease_until` | `utc_datetime_usec` | One process runs the execution until then |
| `recoveries` | `integer` | Times another process had to continue it |
| `schedule_id` | FK | The schedule that started it |
| `failed_execution_id` | FK | The execution whose failure started this one |
| `kind` | `string` | `run`, or a test: `node` (one node), `fix` (a definition that is not saved) and `case` (a case of quality) |
| `answers` | `map` | In a test, what the outside answers, by step or `step:tool` |
| `source_execution_id` | FK | The execution whose data this one uses |
| `target_node_id` | `string` | The node it runs again from, or the only one it tests |
| `allowed_nodes` | `[string]` | Nodes that can call the outside in the test of a fix |
| `parent_execution_id` / `parent_node_id` | FK / `string` | The sub-flow node that started it |
| `wait_event_type` | `string` | Event type the execution is waiting for (halted only) |
| `started_at` | `utc_datetime_usec` | Set when status transitions to `running` |
| `finished_at` | `utc_datetime_usec` | Set on `completed`, `failed`, or `halted` |
| `duration_ms` | `integer` | Wall-clock milliseconds from start to finish |
| `flow_id` | `binary_id` FK | Parent flow |
| `organization_id` | `binary_id` FK | Owning organization |
| `project_id` | `binary_id` FK | Owning project |

### `Blackboex.FlowExecutions.NodeExecution` (`lib/blackboex/flow_executions/node_execution.ex`)
Ecto schema representing the execution of a single node within a `FlowExecution`.

| Field | Type | Description |
|-------|------|-------------|
| `id` | `binary_id` | UUID primary key |
| `node_id` | `string` | Node identifier from the flow definition |
| `node_type` | `string` | Node type (e.g. `"http"`, `"llm"`, `"code"`) |
| `status` | `string` | State machine value (see below) |
| `output` | `Json` | What the node returned: `output`, `state` and, for a condition, `branch` |
| `wait_event_type` | `string` | Event a halted node waits for |
| `wait_until` | `utc_datetime_usec` | When a halted node stops waiting for its event |
| `reused` | `boolean` | A copy of the result of the execution that this one runs again |
| `waits_on` | `[uuid]` | Approvals that a halted node waits for |
| `error` | `string` | Error message when status is `failed` |
| `undone` | `boolean` | If the undo worked, after the flow failed. `nil` when nothing ran |
| `undo_error` | `string` | Why the undo did not work |
| `started_at` / `finished_at` | `utc_datetime_usec` | Timing fields |
| `duration_ms` | `integer` | Execution time in milliseconds |
| `flow_execution_id` | `binary_id` FK | Parent flow execution |

Unique constraint: `(flow_execution_id, node_id)` — one record per node. A node that was interrupted uses it again.

### `Blackboex.FlowExecutions.NodeStep` (`lib/blackboex/flow_executions/node_step.ex`)
What an `ai` node did, in order (`position`). `kind` is `model` (a call to the model: `text`,
`message`, tokens and cost), `tool` (`name`, `arguments`, `result` or `error`, `target_type`,
`target_id`, `needs_approval`) or `answer` (the object with the fields). `message` is a
`Blackboex.LLM.StoredMessage`: it goes back to the provider exactly as it came.

### `Blackboex.FlowExecutions.Lifecycle` (`lib/blackboex/flow_executions/lifecycle.ex`)
Who runs an execution, and how it waits, continues and ends: claims, leases, halts and wake-ups.

### `Blackboex.FlowExecutions.Json` (`lib/blackboex/flow_executions/json.ex`)
Ecto type for any JSON value. `normalize/1` gives a value as it comes back from the database.

### `Blackboex.FlowExecutions.FlowExecutionQueries` (`lib/blackboex/flow_executions/flow_execution_queries.ex`)
Query builders only — no `Repo` calls, no side effects.

| Function | Description |
|----------|-------------|
| `runs/0` | Executions that did the work of a flow. Every list and number starts here, so tests are not counted |
| `list_for_flow/1` | The runs of a flow, newest first |
| `with_result_of/3` | The last runs that have the result of a node |
| `fix_tests/2` | The tests of a definition as the fix of an execution |
| `by_id/1` | Single execution by ID |
| `by_org_and_id/2` | Single execution scoped to org (prevents IDOR) |
| `with_node_executions/1` | Preloads `node_executions`, in the order they started |
| `claimable/2`, `locked/1` | The execution when it is free to run; the execution with a row lock |
| `interrupted/1` | Executions whose process died |
| `children/1`, `children/2` | Executions that the nodes started, all or with some statuses |
| `summaries/1` | Id, step, status and flow of some executions, without their data |
| `waiting_nodes/2` | Nodes that wait, by event or by node id |

## Status State Machines

### FlowExecution statuses
```
pending → running → completed
                 → failed
                 ⇄ halted   (waits for an event, or for a sub-flow that waits)
```
`halted` executions store `wait_event_type`. `resume/3` makes them `running` again.

### NodeExecution statuses
```
pending → running → completed
                 → failed
                 → halted → completed
skipped   (branch not taken)
```

## Public API

| Function | Signature | Returns | Description |
|----------|-----------|---------|-------------|
| `create_execution/3` | `(Flow.t(), input, origin)` | `{:ok, FlowExecution.t()}` | Creates a `pending` execution for the given flow and input |
| `get_execution/1` | `(id)` | `FlowExecution.t() \| nil` | Loads by ID with node_executions preloaded |
| `related/1` | `(execution)` | `%{started_by: summary \| nil, started: [summary]}` | The runs around this one: of the flow that runs it or that failed, and of the flows that its steps ran |
| `get_execution_for_org/2` | `(org_id, id)` | `FlowExecution.t() \| nil` | Org-scoped fetch (use this from web layer) |
| `get_execution_for_flow/2` | `(flow_id, id)` | `FlowExecution.t() \| nil` | Flow-scoped fetch for public status URLs |
| `last_runs/2` | `([Flow.t()], count)` | `%{flow_id => [map()]}` | The last runs of each flow, the oldest first, for a list |
| `recent_failures/3` | `(project_id, since, count)` | `[FlowExecution.t()]` | The last runs that failed, with their flow. A flow that took down the one that called it is not there: its caller is |
| `list_executions_for_flow/3` | `(flow_id, filter \\ "all", page \\ 1)` | `[FlowExecution.t()]` | A page of its history, 25 at a time, the last ones first |
| `history_filters/0` | `()` | `[String.t()]` | `all`, `completed`, `failed`, `waiting` (halted) and `running` (also pending) |
| `count_executions_for_flow/1` | `(flow_id)` | `%{filter => count}` | How many each filter has |
| `pages/1` | `(count)` | `integer` | How many pages it makes |
| `complete_execution/3` | `(execution, output, duration_ms)` | `{:ok, FlowExecution.t()}` | Sets status `completed`, output, `finished_at`, and duration |
| `fail_execution/2` | `(execution, error)` | `{:ok, FlowExecution.t()}` | Sets status `failed`, the error message, `finished_at` and duration |
| `merge_shared_state/2` | `(execution_id, map())` | `:ok` | Atomically merges new key-value pairs into `shared_state` via Postgres JSONB merge |
| `claim/1` | `(id)` | `{:ok, FlowExecution.t()} \| :busy` | Takes an execution to run it. One process at a time |
| `renew_lease/1` | `(id)` | `:ok` | Keeps it |
| `load_plan/1` | `(execution)` | `FlowExecution.t()` | Loads its definition and saved nodes |
| `definition/1` | `(id)` | `map()` | The flow as it was when the execution started |
| `list_executions_with_result/2` | `(flow_id, [node_id])` | `[FlowExecution.t()]` | The last 20 where one of these nodes completed, or any without nodes |
| `found/1` | `([id])` | `%{id => [result]}` | What searches in documents, sub-flows and the tools of the AI gave: the sources of an answer |
| `last_fix_test/2` | `(source_id, definition)` | `FlowExecution.t() \| nil` | The last test of a definition as a fix |
| `allow_node/2` | `(id, node_id)` | `{:ok, NodeExecution.t()} \| {:error, :not_waiting}` | Lets a node of the test of a fix call the outside |
| `reuse_nodes/3` | `(id, source_id, node_ids)` | `:ok` | Copies the results of some nodes from another execution |
| `origin/1` | `(execution)` | `%{depth, interface_id}` | How many executions are above it, and the form or chat where the first one began |
| `halt/2` | `(id, node_ids)` | `:halted \| :continue` | Stops it, unless a node already got its answer |
| `resume/3` | `(id, {:event, type} \| {:node, id}, payload)` | `:ok \| {:error, :not_waiting}` | Answers the nodes that wait |
| `finish/2` | `(id, fun)` | `FlowExecution.t() \| nil` | Ends it and returns the parent that must run |
| `cancel/2`, `cancel_children/2` | `(id, reason)` | `:ok` | Fails what did not end |
| `child/4` | `(flow, input, parent_id, node_id)` | `FlowExecution.t()` | Finds or creates the execution of a sub-flow node |
| `waiting_children/1` | `(id)` | `[FlowExecution.t()]` | Sub-flows that did not end |
| `list_interrupted/0` | `()` | `[FlowExecution.t()]` | Executions whose process died |
| `start_node_execution/3` | `(execution_id, node_id, type)` | `NodeExecution.t()` | Records that a node runs, also the second time |
| `skip_nodes/2` | `(execution_id, [{node_id, type}])` | `:ok` | Records a branch not taken |
| `halt_node_execution/3` | `(node_exec, wait, state)` | `{:ok, NodeExecution.t()}` | Records that a node waits: `:event_type`, `:timeout_ms`, `:waits_on` |
| `answer_wait/2` | `(id, fun)` | result of `fun` | Runs `fun` with the execution locked, to save an answer |
| `list_steps/1`, `add_steps/2`, `update_step/2` | `(node_execution_id)`, `(node_execution_id, attrs)`, `(step, attrs)` | `[NodeStep.t()]`, … | The steps of an `ai` node |
| `complete_node_execution/3` | `(node_exec, output, duration_ms)` | `{:ok, NodeExecution.t()}` | Marks node completed |
| `fail_node_execution/2` | `(node_exec, error)` | `{:ok, NodeExecution.t()}` | Marks node failed |
| `undo_node_execution/3` | `(execution_id, node_id, :ok \| {:error, text})` | `:ok` | Saves if the undo of a node worked |
| `hide_secrets/1` | `(execution)` | `FlowExecution.t()` | The values of the env vars become `{{env.NAME}}`. For every screen, prompt and JSON that shows the steps |
| `url/2`, `resume_url/2`, `resume_url/3` | `(flow, id)`, `(flow, id, event_type)` | `String.t()` | The public addresses of an execution, and where its event goes |
| `resume_segment/1` | `(event_type)` | `String.t()` | The name of an event in an address |

## Invariants

- External callers NEVER import `FlowExecutionQueries` or schema modules directly — always go through `Blackboex.FlowExecutions`
- `get_execution_for_org/2` must be used from web/HTTP layers to prevent IDOR — raw `get_execution/1` is for internal worker use only
- `merge_shared_state/2` uses a Postgres JSONB merge (`||`) — it is non-transactional relative to other execution updates; callers must tolerate last-write-wins semantics
- A `FlowExecution` in `completed` or `failed` status is terminal — `FlowExecutionWorker` skips re-execution on retry for idempotency
- Node executions have a unique constraint on `(flow_execution_id, node_id)` — one record per node
