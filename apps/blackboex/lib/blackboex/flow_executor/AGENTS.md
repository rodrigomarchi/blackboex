# AGENTS.md — Flow Executor

Parses, validates and runs flow definitions. A flow is a graph without cycles: one start node, and
nodes that can have many entries and many exits.

## Architecture

```
FlowExecutor (facade)
  ├── BlackboexFlow     — Validates the canonical JSON format (14 node types)
  ├── EnvResolver       — Replaces {{env.X}} placeholders
  ├── DefinitionParser  — JSON to ParsedFlow / ParsedNode
  ├── CodeValidator     — Syntax and security checks of the code in nodes
  ├── Check             — Whether a definition can run. The activation and the flow agent both ask it
  ├── Graph             — The order of the nodes, when each one can run and what it receives
  ├── Runner            — Runs the nodes, saves each one, undoes them on failure
  │   └── NodeRunner    — One node: skip condition, run, retries, undo
  │       └── Nodes     — Module and options of each node type
  ├── Node              — Behaviour of the node modules (`nodes/*.ex`)
  ├── CodeEvaluator     — The only place that evaluates user code
  ├── Template          — `{{input.a.b}}`, `{{state.x}}` and `{{input}}` in texts
  ├── ChildFlow         — Runs another flow for a node: `sub_flow`, or a tool of `ai`
  ├── Replay            — Creates executions from the data of one that ended
  ├── Rehearsal         — The answers of a test (of a fix or of quality), without calling the outside
  ├── Ai.Tools          — The APIs and flows that an `ai` node can use
  └── Ai.Writing        — In a chat, sends the text while the model writes it, each 100 ms. Only of the
                          `ai` nodes whose text is the answer of the flow: just End nodes after them
```

## Public API

| Function | Purpose |
|----------|---------|
| `execute_sync(flow, input)` | Creates an execution and runs it |
| `execute_async(flow, input, origin)` | Creates an execution and leaves it to `FlowExecutionWorker`. `origin` says what started it: `:schedule_id` or `:failed_execution_id` |
| `accepts?(flow, input, unknown \\ [])` | If an input has what the Start step asks for, except inside the `unknown` fields |
| `accepts_failure?(flow)` | If a flow can run when another one fails. The editor only offers these ones |
| `execute(execution_id)` | Runs what is missing of an execution. The only way anything runs |
| `resume(execution_id, event_type, payload)` | Answers the node that waits, also in a sub-flow, and continues |
| `run_again(execution, from \\ nil)` | Creates an execution that continues one that ended, from a node or from the failure |
| `reused_nodes(execution, from \\ nil)` | The nodes that `run_again/2` does not run |
| `received(execution, node_id, definition)` | What a node received that time: `%{input: _, state: _}` |
| `entries(definition, node_id)` | The nodes before a node, and if `:one` or `:many` of them can arrive. Also of a flow that is not finished |
| `walk(definition, follow?)` | The nodes in the order they run |
| `test_node(execution, node_id, definition)` | Creates an execution of one node, with what it received |
| `test_fix(execution, definition)` | Creates an execution that tests a definition that is not saved |
| `allow_call(test, node_id)` | Lets the test of a fix call the outside where it stopped |
| `outside(flow)` | The steps, and the tools of its AI, whose answers a test of quality needs: `%{key, name, step, type}` |
| `answers(execution, definition)` | What each of them answered that time, by `key` |
| `calls_outside?(type)` | Whether a node type calls something outside the flow |
| `recover_interrupted()` | Enqueues the executions whose process died |

`execute_sync`, `execute`, `resume` and `allow_call` return an outcome: `{:ok, %{output: _}}`,
`{:ok, %{halted: true, event_type: _}}`, `{:ok, %{running: true}}` or `{:error, %{error: _}}`.
`resume/3` can also return `{:error, :not_waiting}`.

## Error flow

When an execution fails and its flow has an `error_flow`, that flow starts in the same transaction
as the failure. It gets `flow_id`, `flow_name`, `execution_id`, `error`, `node` (`id` and `name`),
`input` and `failed_at`. A sub-flow only fails its parent, and an error flow that fails does not
start another one, so there are no loops.

## How a flow continues

`execute/1` claims the execution, loads the saved nodes and gives them to `Runner`. A saved node
does not run again. So these are the same case:

- **New**: nothing is saved
- **Start**: the payload is in `state["start"]` in every step, unless the flow declares a variable with this name
- **Request**: a flow that a webhook started has `state["request"]` (method, headers, query). It is in `shared_state` of the execution, and `run_again` and the tests keep it
- **Resume URL**: a flow with a `webhook_wait` has `state["resume_url"]`. A step gives `{{state.resume_url}}/EVENT` to the other system
- **Webhook**: `FlowExecutions.resume/3` saves the payload as the output of the `webhook_wait` node
- **Wait that timed out**: the same, with `%{"timed_out" => true}`
- **Deploy or crash**: the lease (60 s, renewed every 20 s) expires, and the job that runs each
  minute enqueues the execution. The node that was running starts again
- **Person that decided**: `Approvals.decide/4` enqueues the execution. The node runs again and
  finds the decision
- **Sub-flow that ended**: it wakes its parent, whose `sub_flow` node runs again and finds it

An execution keeps the definition it started with. After 20 interruptions it is given up.

## Running again and testing

`Replay` creates the execution and copies saved results to it. `execute/1` runs it like any other,
so there is no second way of running a flow.

- **A saved result is used again** when nothing that led to it changed: the node, its connections and
  every node before it. The name and the place of a node do not count. A node with undo runs again,
  because the failure reverted it.
- **`run_again`** always uses the flow as it is saved now, and calls the outside. What it reused is
  never undone.
- **`test_node`** (`kind: "node"`) runs one node. `approval` and `webhook_wait` cannot be tested.
- **`test_fix`** (`kind: "fix"`) uses the saved answers of the nodes that reach the outside. Without
  an answer it stops there, until a person allows that call. Delays do not wait.
- **A case of quality** (`kind: "case"`, `Blackboex.Quality`) uses the `answers` saved in the execution. Its AI
  is really called, and nobody has to approve a tool. A step without an answer fails.
- Tests undo nothing, start no error flow, and are not in the history or in the numbers.

## Nodes

A node module implements `Node`: `run/3`, and optionally `retry?/1` and `undo/4`. Its arguments
are `%{input: _, state: _}`.

| Type | Module | Notes |
|------|--------|-------|
| `start` | `Start` | Validates the payload, creates the state |
| `elixir_code` | `ElixirCode` | `{output, state}` or a value. `env` binding. Undo code |
| `condition` | `Condition` | Returns `:branch`, the port to follow |
| `http_request` | `HttpRequest` | Interpolation (inside of a JSON, escaped: `Template.render_json/2`), auth. Private addresses are refused, also in a redirect (`Blackboex.Network`). Without `expected_status`, any 2xx. The undo request has the same headers and auth, and `{{result…}}` is the answer of the call. `body_type`: `text` (`body_template`), `file` (`body_file`) or `form` (`body_parts`). An answer that is not a text becomes a file of the project. POST and PATCH send an `Idempotency-Key` |
| `delay` | `Delay` | At most 5 minutes |
| `sub_flow` | `SubFlow` | Runs a child execution, linked by `parent_execution_id`. At most 5 levels, and 10 minutes (`ChildFlow.timeout_ms/0`, also for a flow as a tool of `ai`) |
| `for_each` | `ForEach` | Runs code for each item, in batches |
| `webhook_wait` | `WebhookWait` | Returns `{:wait, _}`: the branch stops until its event |
| `ai` | `Ai` | Asks a model, which can use tools. The text is always a stream, also when nobody reads it. See below |
| `approval` | `Approval` | Waits for a person. Port 0 approved, 1 rejected or expired. The decision is in `state["approval"]`. With `link_flow_id`, that flow runs as a sub-flow and sends the link of a page for a person without an account; if it fails, the node fails |
| `table` | `Table` | Finds, inserts, updates or deletes rows of a table of the project. See below |
| `knowledge` | `Knowledge` | Searches a collection of documents of the project. See below |
| `debug` | `Debug` | Logs an expression |
| `fail` | `Fail` | Ends the flow with a message |
| `end` | `EndNode` | Maps the state to the response |

To add a type: its module, a clause in `Nodes.fetch/1`, `BlackboexFlow` and `DefinitionParser`. Any
type can have a `skip_condition`, and `CodeValidator` checks it.

### The `ai` node

`instructions`, `answer_format` (`text` or `fields`), `answer_fields`, `state_key`, `max_turns` (10,
at most 50) and `tools`: `[{type: "api" | "flow" | "table" | "knowledge", id, approval, actions}]`, at most 30, of the same
project.

- It reads the files of its input and the ones that the instructions name: images as they are, and
  documents as text (`Knowledge.read/2`). A PDF goes as it is when `LLM.reads_pdf?/1`. The model
  hears about a file that it cannot read. At most 10, and in a chat the newest ones first
- In the last turn no tool runs: nobody would read what it gives, and it could change something
- The title of an approval is `Ai.Tools.question/2`
- Without tools it is one question. With tools, the model calls them until it has the answer.
- With `fields`, a last call turns the answer into an object that `SchemaValidator` checks.
- Each step is a `FlowExecutions.NodeStep`, saved when it happens. The node always continues after
  the last one, so a deploy or an approval of days repeats at most the step that was running.
- A tool with `approval` waits for a person. A refusal goes to the model as the result of the call,
  with the note, and it can try something else.
- A table is one tool. `actions` says what it can do (`find`, `insert`, `update`, `delete`), and
  without it, only `find`. Only the ones that change the table wait for a person.
- A collection of documents is one tool with a `query`. It gives 6 pieces and never waits for a person.
  In a chat, the model writes the `source` of each piece that it uses.
- An error of a tool also goes to the model. An error of the provider fails the node, with a
  sentence. `LLM.Operation` already repeated what can pass, so the node does not retry it.
- What comes from the flow or from a tool is wrapped as untrusted data
  (`PromptFragments.untrusted_data_wrapper/2`).
- The calls go through `Blackboex.LLM`, with the operation `flow_ai`.

### The `table` node

`table_id`, `operation` (`find`, `insert`, `update`, `delete`), `filters`
(`[{column, operator, value}]`), `values` (`{column: text}`), `state_key` (`table`). For `find`:
`result` (`list` or `first`), `sort`, `sort_direction`, `limit`. For `update`: `insert_missing`. For
`insert`: `undo`, which deletes the row when the flow fails later.

- Values and filters are texts with `{{input.x}}` and `{{state.x}}`. A placeholder alone keeps the
  type of its value (`Template.value/2`).
- `update` and `delete` need a filter, and a filter whose value is empty is an error: it never
  means "all".
- The id of a new row comes from the execution of the node, so a node that runs again after a
  deploy does not add a second row.
- To write counts as acting outside the flow (`Nodes.calls_outside?/2`): the test of a fix asks
  before. To read does not.

### The `knowledge` node

`collection_id`, `query` (a text with placeholders), `limit` (5, at most 20) and `state_key`
(`knowledge`). The output is a list of pieces, the best one first: `text`, `section`, `page`, `document`,
`document_id` and `source`. Nothing found is an empty list, and an empty question is an error.

## Invariants

- **Data between nodes is JSON** (`FlowExecutions.Json`): text keys, no atoms. A value that is not
  JSON fails its node. That is why a flow behaves the same live and after a deploy
- **Branches run at the same time**, each node in its own process. Only the Runner saves
- **Branch not taken**: its nodes are saved as `skipped` and never run, up to the node where another
  branch arrives
- **Many entries**: the node runs once, after all the nodes before it ended or were left out. Its input
  depends on the drawing and not on the execution. When a decision (`condition` or `approval`) lets
  only one entry arrive, it is the result of that one. When more than one can arrive, it is a map by the
  id of each node, with the ones that did
- **State of many entries**: what all of them wrote. An old value never wins over a new one, and when
  two wrote the same variable, the later one in the order of `Graph` wins, in every execution
- **Several end nodes**: the first one that ran, in the order of the definition, gives the output
- **Failure**: no other node starts, the running ones finish, and the completed ones are undone,
  last first
- **Undo**: `NodeRunner.undo/4` has the same retries. What it gives is saved in `undone` and `undo_error`
  of the node
- **Retries**: `max_retries` (3 by default), 500 ms then twice as long, up to 10 s. The error says how many
- **Secrets**: errors are saved without the values of the env vars. The outputs keep them, because the next
  node needs them, and `FlowExecutions.hide_secrets/1` hides them from who reads
- **Errors** are sentences with the names of the steps (`Check.sentence/2`), never Elixir terms
- **Limits**: 100 nodes, 500 edges
- **Code**: `CodeEvaluator` validates and evaluates it (allowlist from `LLM.SecurityConfig`)

## Tests

| Test | Coverage |
|------|----------|
| `graph_test.exs` | How many entries can arrive, order |
| `runner_test.exs` | Branches, joins, failures, retries, undo |
| `replay_test.exs` | Running again, the test of a node and of a fix |
| `resume_test.exs` | Webhooks, timeouts, sub-flows, deploys, leases |
| `flow_webhook_resume_test.exs` (web) | Start and resume over HTTP |
| `*_e2e_test.exs` | Templates |
| `nodes/*_test.exs` | Each node type |

HTTP nodes never reach the network: `Req.Test.stub(Blackboex.FlowHttpStub, fun)`.
