# AGENTS.md — Agent Context (API family)

AI code generation/editing for APIs. Entry point: `Blackboex.Agent` facade.
The API family runs on the `Blackboex.Agents` runtime. This directory has what only APIs need:
the facade and the cycle that builds (`CodePipeline`).

## Architecture

```
Agent.start_edit/3                                 ← public facade (returns {:ok, api_id})
  └─→ Agents.Engine.start(Adapters.Api, api, scope, msg)
        └─→ Oban Agents.KickoffWorker (queue: :agents, unique: [keys: [:subject_id], period: :infinity])
              ├─→ AgentConversations.get_or_create_active_conversation(%{type: :api, ...})
              ├─→ AgentConversations.create_run + initial :user_message event
              ├─→ broadcasts {:agent_run_started, …} on the subject topic
              └─→ Agents.Session → Agents.ChainRunner → Adapters.Api
                    ├─ run_pipeline/3  → CodePipeline (examples→code→compile→run examples→docs)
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
The adapter reads the current files, runs the cycle, and creates a reviewable `ArtifactProposal`. On a successful agent enqueue the facade flips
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
- `run_pipeline/3` — runs `CodePipeline`,
  wiring `PipelineBridge.build_broadcast_fn/1` + `build_token_callback/1`.
  It loads the current source and test files. The ones of a new API (`Apis.scaffold?/2`) count as none.
  `ChainRunner` adds the tokens and the cost of each call to the run.
- `apply_result/2` — creates a pending `ArtifactProposal` for API agent
  output. Files, versions, schema registration, and published runtime changes happen only
  when the user accepts the proposal from the main editor shell. Returns a plain map
  (`status`/`code`/`test_code` + `proposal_id`) that the generic `ChainRunner` merges
  into the run `output`, completion columns, and the `:agent_run_completed` broadcast.
- `on_cancel/1` — clears `Api.generation_status`, so the API is not busy after a person cancels.
- `on_failure/2` — flips `Api.generation_status` to `"failed"` and writes `generation_error`.

### PipelineBridge (`adapters/api/pipeline_bridge.ex`)

Translates the pipeline's step/file event stream into (a) persisted `AgentEvent`s
(`:tool_call`/`:tool_result`, using the tool_* columns) and (b) the rich PubSub tuples
the editor LiveView consumes, on the topic of the API. `report/0` has the report of
validation of what was generated, for the proposal. It emits `:agent_action`/`:tool_result`
(not `:step_*`), plus `:file_started`/`:file_completed`/`:agent_streaming`.

## The cycle (`Agent.CodePipeline`)

The design and the reasons are in `docs/code-generation.md`.

| Step | Module | What happens |
|------|--------|--------------|
| Understand | `Examples`, `Prompts.examples_system/1` | One call writes examples and assumptions from the request and the current files. It never sees new code. When the request is only a question, or needs what an API does not reach (`PromptFragments.api_reach/0`, which the plan also reads), it says it and the run ends, with `%{kind: :explain}` |
| Build | `Answer` | The model writes files as text: whole, or with SEARCH/REPLACE edits. One conversation until the end |
| Prove | `Checks` | Compiles and lints all files, and runs the examples (as a file of tests) and the tests that the API had. What came goes back to the model |
| Disputes | `Examples.decide/2`, `Prompts.judge_system/0` | The writer cannot change an example. It can say that one is wrong, once, and a call that does not see the code decides |
| Docs | `Docs.DocGenerator` | Only when all pass |

`Model` makes the calls: always streams, and only text goes back in a conversation (no reasoning).

**Limits:** 6 answers of code, or the same problem 3 times. Then the best code that compiled is a `:partial`.

**Rule:** the number of calls is 3 when all goes well (examples, code, docs). Measure before you add one:
`mix blackboex.bench --only api_freight`, one at a time.

## What a run gives

- **Only the files that change.** The others stay as they are, also in their format.
- **The examples are the tests.** They go to `/test/handler_test.ex` in a new API, and the next runs add
  theirs to the same file (`Examples.add_to/2`). When the tests are of a person, they go to a file of their own
  (`/test/examples_test.ex`): those belong to the person, and also run.
- **Code that did not change is never "ready".** The summary says that it did not change, without the assumptions and
  without paying for docs. When the tests did not change either, there is no proposal. An edit that was not applied goes back to
  the model, also when all the tests pass.
- **What the request left open** is in the summary, for the person to see.
- **Code that compiles is never lost.** The best one goes to `:on_partial` at once. When the time, a limit or the
  provider stops the run later, the person gets a `:partial` proposal with the reason.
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
  tuples (`:agent_streaming`/`:agent_action`/`:tool_result`/`:file_*`) and the end, `{:agent_run_completed, %{run_id, result}}` or
  `{:agent_run_failed, %{run_id, reason}}`. Each one has the `run_id`. `result.status` is an
  **atom** (`:completed`/`:partial`).

## Guardrails

- The limits of the cycle and 20 minutes (`Adapters.Api.timeout_ms/0`). There is no limit of cost in
  a run: the limits of spending of the project have it.
- Liveness: long steps call `AgentConversations.touch_run/1`; `Agents.Engine.end_interrupted_runs/0`
  ends the runs that stopped.
- **Every exit says why:** `CodePipeline` returns `{:ok, _}`, with `partial: true` and the reason in the summary, or
  `{:error, sentence}`. The raw detail stays in the logs.
- **No silent change of a test:** see Disputes. What still fails has its name in the summary.

## Tests

- `Blackboex.AgentIntegrationTest` (`@moduletag :integration`) — start/enqueue contract
  from `Agent.start_edit/3` (unified `Agents.KickoffWorker` args,
  `generation_status` flip, `:agent_busy`) + the failure path through `Agents.ChainRunner`
  (no usable result → failed run + `:agent_run_failed` + `on_failure` flips status) +
  cancellation safety (late edit success creates no proposal after cancel).
- `Blackboex.Agent.CodePipelineTest` — the cycle, with a provider that answers each step.
- `Blackboex.Agent.AnswerTest` and `ExamplesTest` — what is read from the model.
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
   as `:edit`. The current files are context.
2. **Artifact proposal invariant** — API agent completion creates a durable
   **pending** `ArtifactProposal`; files, versions, schema registration, and published
   behaviour change only on acceptance. Streaming events (`file_started`/`file_completed`) are UI-only, carry `run_id`, and must not write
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
