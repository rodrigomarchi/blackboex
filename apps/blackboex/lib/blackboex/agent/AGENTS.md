# AGENTS.md — Agent Context (API family)

AI code generation/editing for APIs. Entry point: `Blackboex.Agent` facade.
The API family runs on the `Blackboex.Agents` runtime. This directory has what only APIs need:
the facade, the multi-file `CodePipeline` (+ `Pipeline.*`) and `FixPrompts`.

## Architecture

```
Agent.start_edit/3                                 ← public facade (returns {:ok, api_id})
  └─→ Agents.Engine.start(Adapters.Api, api, scope, msg)
        └─→ Oban Agents.KickoffWorker (queue: :agents, unique: [keys: [:subject_id], period: :infinity])
              ├─→ AgentConversations.get_or_create_active_conversation(%{type: :api, ...})
              ├─→ AgentConversations.create_run + initial :user_message event
              ├─→ broadcasts {:agent_run_started, …} on the subject topic
              └─→ Agents.Session → Agents.ChainRunner → Adapters.Api
                    ├─ run_pipeline/3  → CodePipeline (plan→generate→format→compile→test→docs)
                    │                     wired through Adapters.Api.PipelineBridge (rich events)
                    └─ apply_result/2  → ArtifactProposal draft for user review
```

Persistence is `Blackboex.AgentConversations` (`agent_conversations`/`agent_runs`/
`agent_events`).

## Agent Facade (`agent.ex`)

```elixir
Agent.start_edit(Api.t(), scope, instruction) :: {:ok, api_id} | {:error, term()}
Agent.start_plan(Api.t(), scope, message) :: {:ok, api_id} | {:error, term()}
```

Thin delegation to `Agents.Engine.start/5`.
The adapter reads the current files (including scaffold placeholders), plans the
target multi-file artifact, writes the files that must change, validates it, and creates a
reviewable `ArtifactProposal`. On a successful agent enqueue the facade flips
`Api.generation_status` to `"generating"` so the editor reflects in-flight work
immediately. Message validation (`:invalid_message`,
`:empty_message`, `:message_too_long`), authorization, and `:agent_busy` dedup live
in the Engine + `Adapters.Api.authorize/3` + the worker's unique constraint.

**Plan-first (`start_plan/3`):** opt-in "plan before implement" — `Engine.start`
with `mode: :plan` drafts a reviewable `Plan` (subject `:api`) via the adapter's
`plan_pipeline/3` + `Agents.PlanGenerator`, WITHOUT touching the API.
No `generation_status` flip while planning. UI: the editor `ChatPanel` renders the
shared `<.plan_review_card>` + `<.plan_first_toggle>` (see
`agents/AGENTS.md` → "Planning mode").

## Unified Adapter (`Blackboex.Agents.Adapters.Api`)

The API-specific behaviour for the generic runtime (see `lib/blackboex/agents/`):

- `subject_type/0` → `:api`; `authorize/3` (org match); `load_subject/1`; `build_run_args/3` (always `:edit`).
- `run_pipeline/3` — runs the reused planned `CodePipeline` change flow,
  wiring `PipelineBridge.build_broadcast_fn/1` + `build_token_callback/1`.
  It loads current source/test files and passes them as context; blank APIs and
  APIs with scaffold files use the same path.
  `ChainRunner` adds the tokens and the cost of each call to the run.
- `apply_result/2` — creates a pending `ArtifactProposal` for API agent
  output. Files, versions, schema registration, and published runtime changes happen only
  when the user accepts the proposal from the main editor shell. Returns a plain map
  (`status`/`code`/`test_code` + `proposal_id`) that the generic `ChainRunner` merges
  into the run `output`, completion columns, and the `:agent_run_completed` broadcast.
- `on_failure/2` — flips `Api.generation_status` to `"failed"` and writes `generation_error`.

### PipelineBridge (`adapters/api/pipeline_bridge.ex`)

Translates the pipeline's step/file event stream into (a) persisted `AgentEvent`s
(`:tool_call`/`:tool_result`, using the tool_* columns) and (b) the rich PubSub tuples
the editor LiveView consumes, on the topic of the API. `report/0` has the report of
validation of what was generated, for the proposal. It emits `:agent_action`/`:tool_result`
(not `:step_*`), plus `:file_started`/`:file_completed`/`:manifest_ready`/`:agent_streaming`.

## Pipeline Sub-Modules (`Agent.Pipeline.*`)

`Agent.CodePipeline` is the thin orchestrator. Logic is split by phase:

| Module | Responsibility |
|--------|---------------|
| `Pipeline.Budget` | The calls of a run: how many (15, and 3 more for each file, at most 40), `ask/4` (2 corrections when the answer cannot be read, with `:stream_reset`), the log for the fixes, and `quietly/1` for what the person does not see. Every call is a stream. Puts the text about the tables of the project (`:project_tables`) before each prompt |
| `Pipeline.Generation` | What the model writes: the plan, each file, the tests, the docs |
| `Pipeline.Validation` | `compile/2` and `run_tests/3`, with at most 3 fixes each. A fix of the tests can also change the source. Keeps the last code that compiled |
| `Pipeline.Edits` | `apply/2`: the SEARCH/REPLACE edits of a fix. An edit that does not find its text is a problem that the model reads in the next try |
| `FixPrompts` | `fix_compilation/3` and `fix_tests/3`, with one format of edit (SEARCH/REPLACE by file); all untrusted input goes through `LLM.PromptSanitizer`. |

**Rule:** New pipeline logic goes into the appropriate `Pipeline.*` module, not `CodePipeline`.

## What a run gives

- **Only the files that change.** The plan lists them, and the others stay as they are. All of them are
  compiled, linted and tested together. An empty plan means that only the tests change.
- **Code that compiles is never lost.** It goes to `:on_partial` at once. When the tests, the time, a
  limit or the provider stop the run later, the person gets a `:partial` proposal with the reason.
- **The code of a proposal never loads.** `CodeGen.check_files/2` compiles it with a name of its own, so
  it cannot answer the calls of the API that is published.
- **The live API does not change before a person accepts**, and its `validation_report` neither: the
  report goes with the proposal (`PipelineBridge.report/0`).
- **The model gets the history** of the chat and the approved plan, in `:history` and `:request`.

Every error is a sentence for the person, from `LLM.error_message/1` or from the step. Raw detail stays
in the log.

## Runtime Registration

`Adapters.Api.apply_result/2` does not mutate live `ApiFile` rows. It creates an
`ArtifactProposal`; file upsert, version creation, compilation status, and runtime
registration happen inside `ArtifactProposals.accept_proposal/3`.

## PubSub Topics (`Blackboex.Agents.Topics`)

One topic, `Topics.subject_topic(:api, api_id)`: `:agent_run_started`, the rich intermediate
  tuples (`:agent_streaming`/`:agent_action`/`:tool_result`/`:file_*`/`:manifest_ready`/
  `:stream_reset`) and the end, `{:agent_run_completed, %{run_id, result}}` or
  `{:agent_run_failed, %{run_id, reason}}`. Each one has the `run_id`. `result.status` is an
  **atom** (`:completed`/`:partial`).

## Guardrails

- A limit of calls (`Budget`) and 20 minutes (`Adapters.Api.timeout_ms/0`). There is no limit of cost in
  a run: the limits of spending of the project have it.
- Liveness: long steps call `AgentConversations.touch_run/1`; `Agents.Engine.end_interrupted_runs/0`
  ends the runs that stopped.
- **Every pipeline exit is a structured observation:** each terminal path in
  `Pipeline.Validation` (compile/test fix exhaustion, test timeout, memory
  cap, guarded-LLM error) returns `{:ok, _}` or an error with its reason — never a
  silent drop — which `CodePipeline`/`ChainRunner` map to `:completed`/`:partial`/
  `:failed` with the failure surfaced (raw detail stays in sanitized logs).
- **No silent test deletion:** `PromptFragments.test_rules/0` requires the model
  to fix real defects and forbids deleting a failing test merely to go green;
  any removal of a genuinely-invalid test must be explicit, capped (1-2), and
  justified. Unfixable failures surface to the user, not hidden.

## Tests

- `Blackboex.AgentIntegrationTest` (`@moduletag :integration`) — start/enqueue contract
  from `Agent.start_edit/3` (unified `Agents.KickoffWorker` args,
  `generation_status` flip, `:agent_busy`) + the failure path through `Agents.ChainRunner`
  (no usable result → failed run + `:agent_run_failed` + `on_failure` flips status) +
  cancellation safety (late edit success creates no proposal after cancel).
- `Blackboex.Agent.CodePipelineTest` — the reused pipeline (with `:stream_reset`).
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
   as `:edit`. The current files are context; the pipeline plans and writes the
   files that change, whole.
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
7. **User-facing errors are sentences** — never expose inspected exceptions, changesets,
   provider payloads, or secrets in events/broadcasts; log sanitized details.
