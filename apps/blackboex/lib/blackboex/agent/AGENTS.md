# AGENTS.md — Agent Context (API family)

AI code generation/editing for APIs. Entry point: `Blackboex.Agent` facade.
The API family now runs on the **unified `Blackboex.Agents` runtime** — the old
`Agent.Session`/`Agent.KickoffWorker`/`Agent.RecoveryWorker`/`Blackboex.Conversations`
path is gone. This directory keeps only the reused, API-specific machinery: the
facade, the multi-file `CodePipeline` (+ `Pipeline.*`), `FixPrompts`, and
`Session.SchemaRegistration`.

## Architecture

```
Agent.start_generation/3 | start_edit/3            ← public facade (returns {:ok, api_id})
  └─→ Agents.Engine.start(Adapters.Api, api, scope, msg, run_type: :edit)
        └─→ Oban Agents.KickoffWorker (queue: :agents, unique: [keys: [:subject_id], period: 30])
              ├─→ AgentConversations.get_or_create_active_conversation(%{type: :api, ...})
              ├─→ AgentConversations.create_run + initial :user_message event
              ├─→ broadcasts {:agent_run_started, …} on the subject topic
              └─→ Agents.Session → Agents.ChainRunner → Adapters.Api
                    ├─ run_pipeline/3  → CodePipeline (plan→generate→format→compile→lint→test→docs)
                    │                     wired through Adapters.Api.PipelineBridge (rich events)
                    └─ apply_result/2  → ArtifactProposal draft for user review
```

Persistence is `Blackboex.AgentConversations` (`agent_conversations`/`agent_runs`/
`agent_events`). There is no per-family conversation context anymore.

## Agent Facade (`agent.ex`)

```elixir
Agent.start_generation(Api.t(), scope, trigger_message) :: {:ok, api_id} | {:error, term()}
Agent.start_edit(Api.t(), scope, instruction) :: {:ok, api_id} | {:error, term()}
Agent.start_plan(Api.t(), scope, message, :generation | :edit) :: {:ok, api_id} | {:error, term()}
```

Thin delegation to `Agents.Engine.start/5` with `run_type: :edit`.
`start_generation/3` is a compatibility alias for the same API change flow.
The adapter reads the current files (including scaffold placeholders), plans the
target multi-file artifact, rewrites it as needed, validates it, and creates a
reviewable `ArtifactProposal`. On a successful agent enqueue the facade flips
`Api.generation_status` to `"generating"` so the editor reflects in-flight work
immediately. Message validation (`:invalid_message`,
`:empty_message`, `:message_too_long`), authorization, and `:agent_busy` dedup live
in the Engine + `Adapters.Api.authorize/3` + the worker's unique constraint.

**Plan-first (`start_plan/4`):** opt-in "plan before implement" — `Engine.start`
with `mode: :plan` drafts a reviewable `Plan` (subject `:api`) via the adapter's
`plan_pipeline/3` + `Agents.PlanGenerator`, WITHOUT touching the API.
The approval run always executes through `:edit`; the optional `run_type`
argument is retained only for compatibility. No `generation_status` flip while
planning. UI: the editor `ChatPanel` renders the
shared `<.plan_review_card>` + `<.plan_first_toggle>` (see
`agents/AGENTS.md` → "Planning mode").

## Unified Adapter (`Blackboex.Agents.Adapters.Api`)

The API-specific behaviour for the generic runtime (see `lib/blackboex/agents/`):

- `subject_type/0` → `:api`; `authorize/3` (org match); `load_subject/1`; `build_run_args/3` (always `:edit`).
- `run_pipeline/3` — runs the reused planned `CodePipeline` change flow,
  wiring `PipelineBridge.build_broadcast_fn/1` + `build_token_callback/1`.
  It loads current source/test files and passes them as context; blank APIs and
  APIs with scaffold files use the same path.
  Flattens the pipeline's nested `:usage` to top-level
  `:input_tokens`/`:output_tokens`/`:cost_cents`.
- `apply_result/2` — creates a pending `ArtifactProposal` for API agent
  output. Files, versions, schema registration, and published runtime changes happen only
  when the user accepts the proposal from the main editor shell. Returns a plain map
  (`status`/`code`/`test_code` + `proposal_id`) that the generic `ChainRunner` merges
  into the run `output`, completion columns, and the `:agent_run_completed` broadcast.
- `on_failure/2` — flips `Api.generation_status` to `"failed"` + writes `generation_error`
  and `validation_report["overall"] = "fail"`.

### PipelineBridge (`adapters/api/pipeline_bridge.ex`)

Ports the old `Session.{StreamManager,EventTranslator}` onto the unified runtime.
Translates the pipeline's step/file event stream into (a) persisted `AgentEvent`s
(`:tool_call`/`:tool_result`, using the tool_* columns) and (b) the rich PubSub tuples
the editor LiveView consumes, on the unified **run topic**. Also incrementally writes
`Api.validation_report` for the proposal being generated. It emits `:agent_action`/`:tool_result`
(not `:step_*`), plus `:file_started`/`:file_completed`/`:manifest_ready`/`:agent_streaming`.

## Pipeline Sub-Modules (`Agent.Pipeline.*`) — reused unchanged

`Agent.CodePipeline` is the thin orchestrator. Logic is split by phase:

| Module | Responsibility |
|--------|---------------|
| `Pipeline.Budget` | Token/cost/time guardrails; broadcasts `:stream_reset` on the **unified run topic** (`Agents.Topics.run_topic/1`) when streaming falls back to sync |
| `Pipeline.Generation` | LLM calls for code generation and editing |
| `Pipeline.Validation` | compile → lint → test loop, retry logic |
| `Pipeline.CodeParser` | Parse LLM output (SEARCH/REPLACE or full code) |
| `FixPrompts` | Prompt builders for compile/lint/test correction loops; all untrusted input goes through `LLM.PromptSanitizer`. |

**Rule:** New pipeline logic goes into the appropriate `Pipeline.*` module, not `CodePipeline`.

Pipeline failure broadcasts and run-facing errors must use stable generic messages for
internal/provider failures. Keep raw technical detail in sanitized logs only.

## Runtime Registration

`Adapters.Api.apply_result/2` does not mutate live `ApiFile` rows. It creates an
`ArtifactProposal`; file upsert, version creation, compilation status, and runtime
registration happen inside `ArtifactProposals.accept_proposal/3`.

## Tools

`compile_code`, `format_code`, `lint_code`, `generate_tests`, `run_tests`, `submit_code`.

## PubSub Topics (`Blackboex.Agents.Topics`)

- `agent:subject:api:#{api_id}` (`Topics.subject_topic(:api, api_id)`) — carries
  `{:agent_run_started, %{run_id, subject_type, subject_id, run_type}}`. The editor
  subscribes here on mount, before any run exists.
- `agent:run:#{run_id}` (`Topics.run_topic(run_id)`) — everything else: the rich
  intermediate tuples (`:agent_streaming`/`:agent_action`/`:tool_result`/`:file_*`/
  `:manifest_ready`/`:stream_reset`) and the terminal `{:agent_run_completed,
  %{run_id, result}}` / `{:agent_run_failed, %{run_id, reason}}`. `result.status` is an
  **atom** (`:completed`/`:partial`).

## Guardrails

- Max iterations, max cost (cents), max time (wall-clock); loop detection.
- Violation → run marked `:partial`; failure → `:failed` with `error_message`.
- Liveness: long steps call `AgentConversations.touch_run/1`; stale-run handling
  is owned by the unified agent conversation/runtime layer.
- **Every pipeline exit is a structured observation:** each terminal path in
  `Pipeline.Validation` (compile/lint/test fix exhaustion, test timeout, memory
  cap, guarded-LLM error) returns `{:ok, _}` or `{:error, message}` — never a
  silent drop — which `CodePipeline`/`ChainRunner` map to `:completed`/`:partial`/
  `:failed` with the failure surfaced (raw detail stays in sanitized logs).
- **No silent test deletion:** `PromptFragments.test_rules/0` requires the model
  to fix real defects and forbids deleting a failing test merely to go green;
  any removal of a genuinely-invalid test must be explicit, capped (1-2), and
  justified. Unfixable failures surface to the user, not hidden.

## Tests

- `Blackboex.AgentIntegrationTest` (`@moduletag :integration`) — start/enqueue contract
  from `Agent.start_generation/3`/`start_edit/3` (unified `Agents.KickoffWorker` args,
  `generation_status` flip, `:agent_busy`) + the failure path through `Agents.ChainRunner`
  (no usable result → failed run + `:agent_run_failed` + `on_failure` flips status) +
  cancellation safety (late edit success creates no proposal after cancel).
- `Blackboex.Agent.CodePipelineTest` — the reused pipeline (subscribes to the unified
  run topic for `:stream_reset`).
- `Blackboex.Agent.FixPromptsTest` — correction-prompt builders + sanitization.
- Adapter/bridge/runtime behaviour is covered under `test/blackboex/agents/`.
- Editor LiveView: `BlackboexWeb.ApiLive.Edit.ChatLiveTest`,
  `BlackboexWeb.ApiLive.AgentChatTest` (unified topics + result-map terminals).

## Key Dependencies

- `Blackboex.Agents.{Engine,Session,ChainRunner,KickoffWorker,Topics}` — generic runtime
- `Blackboex.AgentConversations` — conversation/run/event persistence (unified)
- `CodeGen` — compilation, linting; `Testing.TestRunner` — test execution
- `Docs.DocGenerator` — documentation; `LLM.Operation` — guarded LLM + usage rows
- `LLM.CircuitBreaker`, `LLM.PromptSanitizer`

## Gotchas

1. **One API change flow** — blank APIs, scaffolded APIs, and existing APIs all run
   as `:edit`. The current files are context; the pipeline plans and rewrites the
   target artifact instead of diff-editing placeholders.
2. **Artifact proposal invariant** — API agent completion creates a durable
   **pending** `ArtifactProposal`; files, versions, schema registration, and published
   behaviour change only on acceptance. Streaming events (`manifest_ready`/
   `file_started`/`file_completed`) are UI-only, carry `run_id`, and must not write
   `ApiFile` rows.
3. **Cancellation safety** — the generic `ChainRunner` skips `apply_result` for terminal
   (`:cancelled`) runs, so a late edit success cannot create a proposal post-cancel.
4. **LLM wrapper required** — pipeline steps call through `Blackboex.LLM.Operation` so
   circuit breaker, rate limits, and `llm_usage` rows stay consistent; pass the run
   initiator `user_id` for artifact attribution (not LLM usage attribution).
5. **Prompt boundaries** — sanitize current code, instructions, history, and error text
   with `LLM.PromptSanitizer` before interpolation.
6. **Atom status** — run/result statuses are atoms in the unified model
   (`:pending|:running|:completed|:failed|:cancelled|:partial`). Web helpers that match on
   string statuses normalize atoms first.
7. **User-facing errors are generic** — never expose inspected exceptions, changesets,
   provider payloads, or secrets in events/broadcasts; log sanitized details.
