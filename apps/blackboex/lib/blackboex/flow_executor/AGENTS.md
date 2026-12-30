# AGENTS.md — Flow Executor

Parses, validates and runs flow definitions. A flow is a tree: one start node, one input per
node, no fan-in.

## Architecture

```
FlowExecutor (facade)
  ├── BlackboexFlow     — Validates the canonical JSON format (11 node types)
  ├── EnvResolver       — Replaces {{env.X}} / legacy {{secrets.X}} placeholders
  ├── DefinitionParser  — JSON to ParsedFlow / ParsedNode
  ├── CodeValidator     — Syntax and security checks of the code in nodes
  ├── Runner            — Walks the tree, saves each node, undoes them on failure
  │   └── NodeRunner    — One node: skip condition, run, retries, undo
  │       └── Nodes     — Module and options of each node type
  ├── Node              — Behaviour of the node modules (`nodes/*.ex`)
  └── CodeEvaluator     — The only place that evaluates user code
```

## Public API

| Function | Purpose |
|----------|---------|
| `execute_sync(flow, input)` | Creates an execution and runs it |
| `execute_async(flow, input, origin)` | Creates an execution and leaves it to `FlowExecutionWorker`. `origin` says what started it: `:schedule_id` or `:failed_execution_id` |
| `execute(execution_id)` | Runs what is missing of an execution. The only way anything runs |
| `resume(execution_id, event_type, payload)` | Answers the node that waits, also in a sub-flow, and continues |
| `recover_interrupted()` | Enqueues the executions whose process died |

All but `execute_async` and `recover_interrupted` return an outcome: `{:ok, %{output: _}}`,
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
- **Webhook**: `FlowExecutions.resume/3` saves the payload as the output of the `webhook_wait` node
- **Wait that timed out**: the same, with `%{"timed_out" => true}`
- **Deploy or crash**: the lease (60 s, renewed every 20 s) expires, and the job that runs each
  minute enqueues the execution. The node that was running starts again
- **Sub-flow that ended**: it wakes its parent, whose `sub_flow` node runs again and finds it

An execution keeps the definition it started with. After 20 interruptions it is given up.

## Nodes

A node module implements `Node`: `run/3`, and optionally `retry?/1` and `undo/4`. Its arguments
are `%{input: _, state: _}`.

| Type | Module | Notes |
|------|--------|-------|
| `start` | `Start` | Validates the payload, creates the state |
| `elixir_code` | `ElixirCode` | `{output, state}` or a value. `env` binding. Undo code |
| `condition` | `Condition` | Returns `:branch`, the port to follow |
| `http_request` | `HttpRequest` | Interpolation, auth, undo request. POST and PATCH send an `Idempotency-Key` |
| `delay` | `Delay` | At most 5 minutes |
| `sub_flow` | `SubFlow` | Runs a child execution, linked by `parent_execution_id`. At most 5 levels |
| `for_each` | `ForEach` | Runs code for each item, in batches |
| `webhook_wait` | `WebhookWait` | Returns `{:wait, _}`: the branch stops until its event |
| `debug` | `Debug` | Logs an expression |
| `fail` | `Fail` | Ends the flow with a message |
| `end` | `EndNode` | Maps the state to the response |

To add a type: its module, a clause in `Nodes.fetch/1`, `BlackboexFlow` and `DefinitionParser`.

## Invariants

- **Data between nodes is JSON** (`FlowExecutions.Json`): text keys, no atoms. A value that is not
  JSON fails its node. That is why a flow behaves the same live and after a deploy
- **Branches run at the same time**, each node in its own process. Only the Runner saves
- **Branch not taken**: its nodes are saved as `skipped` and never run
- **Several end nodes**: the first one that ran, in the order of the definition, gives the output
- **Failure**: no other node starts, the running ones finish, and the completed ones are undone,
  last first
- **Retries**: `max_retries` (3 by default), 500 ms then twice as long, up to 10 s
- **Limits**: 100 nodes, 500 edges
- **Code**: `CodeEvaluator` validates and evaluates it (allowlist from `LLM.SecurityConfig`)

## Tests

| Test | Coverage |
|------|----------|
| `runner_test.exs` | Branches, failures, retries, undo |
| `resume_test.exs` | Webhooks, timeouts, sub-flows, deploys, leases |
| `flow_webhook_resume_test.exs` (web) | Start and resume over HTTP |
| `*_e2e_test.exs` | Templates |
| `nodes/*_test.exs` | Each node type |

HTTP nodes never reach the network: `Req.Test.stub(Blackboex.FlowHttpStub, fun)`.
