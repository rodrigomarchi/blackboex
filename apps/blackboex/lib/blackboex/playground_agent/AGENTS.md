# PlaygroundAgent

AI chat agent dedicated to Playgrounds. Generates or edits the single-file Elixir
script of a `Blackboex.Playgrounds.Playground`. Separate pipeline from the API
`Blackboex.Agent` — Playground scripts have a simpler model (single file, no
validation/fix loops), a different sandbox (`Blackboex.Playgrounds.Executor`),
and dedicated prompts teaching the model about that sandbox.

## Modules

| Module | Role |
|--------|------|
| `Blackboex.PlaygroundAgent` | Facade — `start/3` rejects malformed/oversized messages, checks org ownership (IDOR), picks `:generate` vs `:edit` from `playground.code`, enqueues `KickoffWorker`, and maps Oban unique conflicts to `:agent_busy`. |
| `PlaygroundAgent.KickoffWorker` | Oban worker on queue `:playground_agent`, `max_attempts: 1`, `unique: [keys: [:playground_id], period: 30]`. Creates conversation + run + initial user-message event, broadcasts `:run_started`, starts `Session`. |
| `PlaygroundAgent.Session` | GenServer — CircuitBreaker check → `Task.Supervisor.async_nolink` on `Blackboex.SandboxTaskSupervisor` → 3-minute timeout. Stores `task_ref` + `task_pid` and kills the async task on timeout. Monitored via Registry `PlaygroundAgent.SessionRegistry`. |
| `PlaygroundAgent.ChainRunner` | Runs the pipeline in the task; on success calls `Playgrounds.record_ai_edit` to apply the edit atomically and broadcasts `:run_completed`; on failure marks run failed and broadcasts `:run_failed`; skips late success/failure persistence for canceled runs. |
| `PlaygroundAgent.CodePipeline` | Single guarded LLM call via `Blackboex.LLM.generate_text/2` or `stream_text/2`. No validation/fix loops. Streams when a `token_callback` is provided. Extracts code via `CodeParser` and returns token/cost metrics. |
| `PlaygroundAgent.CodeParser` | Extracts the first ```` ```elixir/```ex/``` ```` fence; picks up an optional `Summary:` line for `summary`. |
| `PlaygroundAgent.StreamManager` | Buffers LLM tokens in the process dictionary; flushes on 20+ chars or `\n` as `{:code_delta, %{delta, run_id}}` broadcasts. Also exposes `broadcast_run/2`, `broadcast_playground/2`. |
| `PlaygroundAgent.Prompts` | Dedicated system prompts (`:generate` and `:edit`) teaching the model about the Playground sandbox: allowlist (Enum/Map/List/…/Jason), helpers (`Blackboex.Playgrounds.Http`, `…Api`), style (PT comments, `IO.puts`, pipe operator, `{:ok, _} \| {:error, _}` handling), forbidden constructs (`defmodule`, `Function.capture`, `File`, `System`, `:erlang`), and shared fence/cap sanitization for code, messages, and history. |

## Public API

| Function | Signature | Returns | Description |
|----------|-----------|---------|-------------|
| `start/3` | `(Playground.t(), scope(), term()) :: {:ok, Oban.Job.t()} \| {:error, :invalid_message \| :empty_message \| :message_too_long \| :unauthorized \| :agent_busy \| term()}` | Enqueued Oban job or stable error | Validates input and scope, picks `generate`/`edit` run type, enqueues `KickoffWorker` |

`scope` is `%{user: %{id: term()}, organization: %{id: term()}}` — the standard
`Blackboex.Accounts.Scope` struct satisfies this.

## PubSub topics

| Topic | Messages |
|-------|----------|
| `"playground_agent:playground:#{playground_id}"` | `{:run_started, %{run_id, run_type, playground_id}}` |
| `"playground_agent:run:#{run_id}"` | `{:code_delta, %{delta, run_id}}`, `{:run_completed, %{code, summary, run_id, run: Run.t()}}`, `{:run_failed, %{reason, run_id}}` |

`PlaygroundLive.Edit` subscribes to the playground topic in `mount` and to the run topic
when it receives `:run_started`.

## Supervision tree

In `Blackboex.Application`, alongside `Blackboex.Agent.*`:

```elixir
{Registry, keys: :unique, name: Blackboex.PlaygroundAgent.SessionRegistry},
{DynamicSupervisor, name: Blackboex.PlaygroundAgent.SessionSupervisor, strategy: :one_for_one}
```

Tasks run under the shared `Blackboex.SandboxTaskSupervisor`.

## Prompt response contract

The LLM must respond with exactly one fenced Elixir block; everything outside the
fence is ignored for code extraction, but a `Summary: ...` line (if present) becomes
the run's `run_summary`. Failing to emit a code fence yields an error
`"model response did not contain an Elixir code block"` and marks the run failed.

## Budgeting and safety

- Non-binary `message` payloads return `{:error, :invalid_message}`.
- Binary `message` payloads are trimmed to max 10_000 chars.
- Missing `scope.user.id` returns `{:error, :unauthorized}` and must not enqueue a job.
- `playground.organization_id` must equal `scope.organization.id`.
- Session timeout: **3 minutes** (vs 7 min for the API pipeline — single LLM call is fast); timeout kills the async task before marking the run failed.
- Unique-job constraint on `playground_id` for 30s prevents double-click spam; facade conflicts return `{:error, :agent_busy}`.
- `CircuitBreaker.allow?(:anthropic)` gates chain execution; on open, run fails with a
  user-friendly message.
- `CodePipeline` persists `llm_usage` through `LLM.Operation`; `ChainRunner` copies returned token/cost metrics into the run and conversation totals.
- `PlaygroundConversations.cancel_run/1` marks runs `"canceled"`; late chain results must not update `playground.code` or create AI snapshots after cancellation.
- `Prompts.user_message/4` caps current code at 30k chars and neutralizes line-start
  `~~~` / ```` ``` ```` fences in current code, user messages, and history.

## Applying the edit

`ChainRunner.handle_chain_success/2` calls `Blackboex.Playgrounds.record_ai_edit/3`, which
atomically:
1. Creates a `PlaygroundExecution` with `status: "ai_snapshot"` and `code_snapshot: code_before`
   (so the history sidebar can revert the AI's edit by selecting the prior snapshot).
2. Updates `playground.code` to the new code.

## Tests

- `Blackboex.PlaygroundAgent.*Test` — unit tests per module.
- `Blackboex.PlaygroundAgentIntegrationTest` (`@moduletag :integration`) — smoke test running
  `ChainRunner.run_chain` end-to-end with a `Mox`-stubbed `Blackboex.LLM.ClientMock`.
