# AGENTS.md — Agents (unified runtime)

The single generic agent runtime that replaces the five per-family runtimes
(`agent/`, `flow_agent/`, `page_agent/`, `playground_agent/`, `project_agent/`
session+kickoff+chain+stream). Built by the disruptive unification (see
`docs/plans/agent-unification-progress.md`). Persists exclusively through
`Blackboex.AgentConversations` (the unified `agent_*` tables).

## Modules

| Module | Role |
|--------|------|
| `Agents.Adapter` | Behaviour. The ONLY per-family seam. |
| `Agents.Engine` | Public entry every family facade delegates to: validate → authorize → enqueue. |
| `Agents.KickoffWorker` | Single Oban worker (queue `:agents`, `unique [subject_id] 30s`): get-or-create conversation, create run (honors caller `run_id`), seq-0 `user_message`, `:agent_run_started`, start Session. |
| `Agents.Session` | Generic GenServer (timeout/kill_task/async_nolink), keyed by `run_id` under `Agents.SessionRegistry`/`Agents.SessionSupervisor`. Timeout = `adapter.timeout_ms()`. |
| `Agents.ChainRunner` | Runs `adapter.run_pipeline`, then `adapter.apply_result`; persists completion/failure + stats; broadcasts terminals. |
| `Agents.StreamManager` | Generic token buffering → `:agent_delta`; fence parsing delegated to `adapter.parse_stream_chunk/2`. |
| `Agents.Topics` | Unified PubSub vocabulary. |

## Adapter behaviour (`Agents.Adapter`)

Required: `subject_type/0`, `timeout_ms/0`, `authorize/3`, `load_subject/1`,
`build_run_args/3` (run_type + variant `input`), `run_pipeline/3` (reuses the
existing per-family pipeline; gets a `token_sink`), `apply_result/2` (persists the
artifact). Optional: `initial_stream_state/0`, `parse_stream_chunk/2`,
`flush_stream/1` (stateful fence parsing).

Concrete adapters live in `agents/adapters/` (one per family, migrated incrementally).

## Unified PubSub vocabulary (`Agents.Topics`)

```
agent:run:#{run_id}                          # deltas + terminals
agent:subject:#{subject_type}:#{subject_id}  # subject lifecycle

{:agent_run_started,   %{run_id, subject_type, subject_id, run_type}}  # subject topic
{:agent_delta,         %{run_id, kind, delta}}                          # run topic
{:agent_run_completed, %{run_id, result}}                              # run topic
{:agent_run_failed,    %{run_id, reason}}                              # run topic
```

## Invariants

- Run status atoms (`:cancelled`), event_type `:canceled` (single L) — see
  `agent_conversations/AGENTS.md`. ChainRunner skips persistence for `:cancelled` runs.
- `run_pipeline` runs in a `Task.Supervisor.async_nolink` Task; the Session kills
  it on timeout. Never block the Session.
- Adapter module strings in Oban args are resolved with `String.to_existing_atom`
  + a behaviour check — never `String.to_atom/1`.

## Tests

- `Blackboex.Agents.EngineIntegrationTest` (`@moduletag :integration`) — drives the
  whole runtime via a stub adapter (no real LLM), asserting the run lifecycle,
  persistence, and the unified broadcasts.
