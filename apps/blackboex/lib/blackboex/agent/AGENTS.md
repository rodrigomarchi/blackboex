# AGENTS.md — Agent Context

AI code generation orchestration. Entry point: `Blackboex.Agent` facade.

## Architecture

```
Agent.start_generation/3 or Agent.start_edit/3   ← public facade
  └─→ Oban KickoffWorker (queue: generation, max_attempts: 2)
        ├─→ Creates Conversation + Run (Ecto.Multi)
        ├─→ Persists initial user_message Event
        └─→ Starts Agent.Session GenServer
              └─→ Session delegates to Session.* sub-modules
                    └─→ Pipeline.* for code generation phases
```

## Agent Facade (`agent.ex`)

```elixir
Agent.start_generation(Api.t(), scope, trigger_message) :: {:ok, api_id} | {:error, term()}
Agent.start_edit(Api.t(), scope, instruction) :: {:ok, api_id} | {:error, term()}
```

Previously on `Blackboex.Apis` — now lives here. All callers must use `Agent`, not `Apis`.
The facade rejects malformed messages with `:invalid_message`, trims binary
messages, rejects blank or >10,000-character input, verifies the API belongs to
the scope organization, maps Oban unique conflicts to `:agent_busy`, and keeps
edit job args lean. Do not serialize `current_files` into API edit jobs; the
worker does not consume that field.

## Pipeline Sub-Modules (`Agent.Pipeline.*`)

`Agent.CodePipeline` is the thin orchestrator. Logic is split by phase:

| Module | Responsibility |
|--------|---------------|
| `Pipeline.Budget` | Token/cost/time guardrail checks |
| `Pipeline.Generation` | LLM calls for code generation and editing |
| `Pipeline.Validation` | compile → lint → test loop, retry logic |
| `Pipeline.CodeParser` | Parse LLM output (SEARCH/REPLACE or full code) |
| `FixPrompts` | Prompt builders for compile/lint/test correction loops; all untrusted code, errors, failures, and context logs go through `LLM.PromptSanitizer`. |

**Rule:** New pipeline logic goes into the appropriate `Pipeline.*` module, not into `CodePipeline` directly.

Pipeline failure broadcasts and run-facing errors must use stable generic
messages for internal/provider failures. Keep raw or inspected technical detail
in sanitized logs only; do not persist it into conversation events or LiveView
payloads.

## Session Sub-Modules (`Agent.Session.*`)

`Agent.Session` is a thin GenServer shell. Logic is split:

| Module | Responsibility |
|--------|---------------|
| `Session.ChainRunner` | LangChain loop execution, tool dispatch |
| `Session.EventTranslator` | LangChain callbacks → `Conversations.Event` persistence |
| `Session.StreamManager` | Token streaming to PubSub |
| `Session.SchemaRegistration` | Schema extraction and API update after submission |

**Rule:** Keep `Agent.Session` GenServer under 200 lines. Extract new logic to `Session.*`.

**Edit proposal invariant:** `Agent.Session.ChainRunner` must not call `Apis.upsert_files/3`, create a `"chat_edit"` version, or run schema registration for edit completion. Edit completion creates a durable pending proposal through the `Blackboex.Apis` facade; files, versions, schema registration, and published behavior change only after proposal acceptance. Planning and streaming events (`planning_files`, `file_started`, `file_completed`) broadcast UI state only, include `run_id`, and must not write `ApiFile` rows. Late success/failure handlers must skip persistence for `"cancelled"` runs so canceled edits cannot create proposals or overwrite cancellation.

## Two Execution Modes

| Mode | Module | LLM Calls | Use When |
|------|--------|-----------|---------|
| Agentic loop | `Agent.Session` | 8-10 | Complex iterative generation |
| Deterministic | `Agent.CodePipeline` | 2-4 | Predictable flow sufficient |

## Tools (Agentic Mode)

`compile_code`, `format_code`, `lint_code`, `generate_tests`, `run_tests`, `submit_code`

## Guardrails

- Max iterations, max cost (cents), max time (wall-clock)
- Loop detection: repeated identical tool calls
- Violation → run marked `:partial` with `error_summary`

## PubSub Topics

- `run:#{run_id}` — real-time event stream for LiveView
- `api:#{api_id}` — API-level status changes

## Key Dependencies

- `CodeGen` — compilation, linting
- `Testing.TestRunner` — test execution (30s timeout, 20MB heap)
- `Docs.DocGenerator` — documentation generation
- `LLM.Operation` — guarded text/stream LLM execution, circuit/rate checks, usage/cost rows
- `LLM.CircuitBreaker` — session-level fast-fail before starting the chain
- `Conversations` — event/run persistence

## Gotchas

1. **Task.async_nolink for LLM calls** — Session survives LLM failures. Handle `{:DOWN, ref, ...}`.
2. **Timeout cleanup** — Session stores both `task_ref` and `task_pid`; timeout must cancel the timer, kill the async task, mark the run failed, and stop the GenServer.
3. **LLM wrapper required** — pipeline steps must call through `Blackboex.LLM.Operation` (`LLM.generate_text/2` / `LLM.stream_text/2`) so circuit breaker recording, rate limits, and `llm_usage` rows stay consistent.
   `Agent.Session.ChainRunner` must pass the run initiator `user_id` into `CodePipeline`; owner attribution is artifact metadata, not LLM usage attribution.
4. **Prompt boundaries** — API generation/edit prompts, multi-file helper context, and correction prompts must sanitize current code, instructions, history, and error text with `LLM.PromptSanitizer` before interpolation.
5. **Recovery worker** — `RecoveryWorker` runs every 2 min, marks runs stale >120s as `:failed`.
6. **Concurrent runs** — `KickoffWorker` has `unique: [period: 30]` to prevent duplicate runs for same API.
7. **`touch_run/1` is liveness signal** — any long-running step must call it or RecoveryWorker fires.
8. **User-facing errors are generic** — `Session.format_error/1`, pipeline step failures, and kickoff failures must not expose inspected exceptions, changesets, provider payloads, or secrets. Log sanitized details instead.
