# AGENTS.md — Agents (unified runtime)

The single generic agent runtime for the artifact agents
(`agent/`, `flow_agent/`, `page_agent/`, `playground_agent/`
session+kickoff+chain+stream). Persists exclusively through
`Blackboex.AgentConversations` (the unified `agent_*` tables).

## Modules

| Module | Role |
|--------|------|
| `Agents.Adapter` | Behaviour. The ONLY per-family seam. |
| `Agents.Engine` | Public entry every family facade delegates to: validate → authorize → enqueue. `cancel/1` cancels a run and stops its work. `end_interrupted_runs/0` ends the runs whose session died. |
| `Agents.KickoffWorker` | Single Oban worker (queue `:agents`, one run at a time per subject): get-or-create conversation, create run, seq-0 `user_message` (the approved plan, when there is one), `:agent_run_started`, start Session. With no args, each minute, it calls `Engine.end_interrupted_runs/0`. |
| `Agents.Session` | Generic GenServer (timeout/kill_task/async_nolink, `keep_partial/2`), keyed by `run_id` under `Agents.SessionRegistry`/`Agents.SessionSupervisor`. Timeout = `adapter.timeout_ms()`. `stop/1` ends the work of a canceled run. |
| `Agents.ChainRunner` | Runs `adapter.run_pipeline`, then `adapter.apply_result`; persists completion/failure + stats; broadcasts terminals. `handle_partial/3` ends a run that failed with what it had. |
| `Agents.StreamManager` | Generic token buffering → `:agent_delta`; fence parsing delegated to `adapter.parse_stream_chunk/2`. `reset/1` clears the text before a correction. |
| `Agents.PlanGenerator` | Shared single-artifact planner. Typed emission (`LLM.generate_object`, title + steps + assumptions, in words for the person; `:data` of the spec says which tables and documents exist) → `plan_result` (title + editable markdown + steps). Used by every leaf adapter's `plan_pipeline/3`. Test seam `:agent_plan_client`. |
| `Agents.UserPrompt` | User message of every agent: `build/2` (history, current content, request) and `current/4`. The current content is always whole. |
| `Agents.SingleCall` | `run/5`: the call of the flow, page and playground agents. A `check` of the agent reads the answer, and when it refuses, the model hears why and answers again, at most twice. `{:error, problem, result}` is an answer that is still good to show after the last correction. |
| `Agents.TextAnswer` | How the model answers about one text, a page or the code of a playground: the whole text in a block, SEARCH/REPLACE edits of a part, or `Answer:` when nothing changes. `format/2` for the prompt, `read/3` and `check/2` for the answer, `stream_config/2` for the chat. The same text again is never a change. |
| `Agents.FenceStream` | `new/0`, `push/3`, `flush/2`: returns the content of the fenced block as it arrives, or the text of an answer that has none (`:prose`). An answer that matches `:hidden` is not sent. |
| `Agents.Subject` | `types/0`, `put_foreign_key/3`, `validate/1`: type and foreign key of what an agent works on. |
| `Agents.Topics` | Unified PubSub vocabulary. |

## Planning mode (plan → approve → execute)

Every leaf family can optionally **plan before implementing** (opt-in via
`Engine.start(..., mode: :plan)`; default `:direct` = today's behavior).

```
Engine.start(adapter, subject, scope, msg, mode: :plan)
  └─→ run_type :plan → KickoffWorker → Session → ChainRunner
        ├─ run_chain: run_type == :plan ? adapter.plan_pipeline : adapter.run_pipeline
        └─ handle_chain_success: run_type == :plan ?
             persist_plan (generic Plans.create_draft_plan, subject = run's subject;
               steps → ordered PlanTasks; :plan_drafted event; output %{kind: "plan",
               plan_id}; broadcast result %{kind: :plan, plan_id, title, markdown, steps})
             : apply_result (artifact mutation, as before)

Engine.approve_and_execute(plan, scope, user)   # leaf only
  └─→ Plans.approve_plan + Engine.start(adapter, subject, scope, msg,
        approved_plan_id: plan.id, run_type: <stashed>)  → input["approved_plan_id"]
```

- `mode: :plan` stashes the execute `run_type` in the plan run's
  `input["requested_run_type"]`; `approve_and_execute` reads it back. The API
  adapter normalizes execution to `:edit`; flow/page/playground may still
  re-derive generate/edit from subject state.
- `approve_and_execute` resolves the live subject by re-loading the plan's
  anchoring run (`plan.run_id`) — it carries the full org/project/subject scope
  the API adapter's `load_subject/1` needs.

- A `:plan` run **never** touches the artifact; it only persists a polymorphic
  draft `Plan` (subject = the artifact). See `plans/AGENTS.md`.
- Leaf adapters do not stream during planning (the family `parse_stream_chunk`
  fence parsers are code/definition-specific); the plan arrives on the terminal
  `:agent_run_completed` with `result.markdown`.

## What a pipeline receives

`ChainRunner` gives the same options to `run_pipeline/3` and `plan_pipeline/3`:

| Option | What it is |
|--------|------------|
| `:request` | What the model must do. Use it, and not `run.trigger_message`: after an approval it also has the text of the plan that the person approved |
| `:history` | The conversation before this message |
| `:on_usage` | Give it to each call: it adds the tokens and the cost to the run, also when the run fails |
| `:on_partial` | Takes a result that is already good. The Session keeps it, outside of the task, and a failure, a crash or the timeout ends the run as `:partial` with it. A cancel gives nothing |

An error is a sentence for the person, or a reason of `LLM` that `LLM.error_message/1` translates. A
crash goes to the log, and the person reads that it was an internal error.

## Adapter behaviour (`Agents.Adapter`)

Required: `subject_type/0`, `timeout_ms/0`, `authorize/3`, `load_subject/1`,
`build_run_args/3` (run_type + variant `input`), `run_pipeline/3` (reuses the
existing per-family pipeline; gets a `token_sink`), `apply_result/2` (persists the
artifact). Optional: `initial_stream_state/0`, `parse_stream_chunk/2`,
`flush_stream/1` (stateful fence parsing), `on_cancel/1` (after a person cancels), `on_failure/2` (terminal-failure side
effect), `supports_planning?/0` + `plan_pipeline/3` (the planning seam — see
"Planning mode" below; all four leaf adapters implement them via
`Agents.PlanGenerator`).

Concrete adapters live in `agents/adapters/` (one per family, migrated incrementally).

## PubSub (`Agents.Topics`)

```
agent:subject:#{subject_type}:#{subject_id}  # the only topic: everything about all the runs

{:agent_run_started,   %{run_id, subject_type, subject_id, run_type}}
{:agent_delta,         %{run_id, kind, delta}}
{:agent_stream_reset,  %{run_id, doing}}       # another step starts: clear the text. `doing` names it, or is nil
{:agent_run_completed, %{run_id, result}}
{:agent_run_failed,    %{run_id, reason}}      # run_id is nil when no run was created
```

`Topics.subscribe/2` and `Topics.broadcast/2` (takes the run) are the only way in and out. There
is no topic per run on purpose: a screen would have to subscribe after the run started, and
would lose the end of a quick one.

## Invariants

- Run status atoms (`:cancelled`), event_type `:canceled` (single L) — see
  `agent_conversations/AGENTS.md`. ChainRunner changes nothing in a run that ended (`AgentRun.ended?/1`).
- **A run always ends, and always broadcasts its end.** The Session ends it on success, failure,
  timeout and shutdown (`terminate/2`), KickoffWorker when it cannot start, and
  `Engine.end_interrupted_runs/0` when the machine died.
- `run_pipeline` runs in a `Task.Supervisor.async_nolink` Task; the Session kills
  it on timeout. Never block the Session.
- The time of a run has room for the corrections: 10 minutes for flow, page and playground, and 20 for the
  API. `@interrupted_after_ms` of the Engine (30 minutes) must stay longer than all of them.
- Adapter module strings in Oban args are resolved with `String.to_existing_atom`
  + a behaviour check — never `String.to_atom/1`.

## Tests

- `Blackboex.Agents.EngineIntegrationTest` (`@moduletag :integration`) — drives the
  whole runtime via a stub adapter (no real LLM), asserting the run lifecycle,
  persistence, and the unified broadcasts.
