# FlowAgent

AI chat agent dedicated to Flows. Creates/edits a Flow's JSON `definition`, or
answers questions about it. **Migrated onto the unified `Blackboex.Agents`
runtime** (`agent_conversations`/`agent_runs`/`agent_events` via
`Blackboex.AgentConversations`). `Blackboex.FlowAgent` is now a thin facade; the
generic engine owns persistence, streaming, lifecycle, and PubSub. The only
flow-specific code is the adapter + the reused definition pipeline.

## Modules

| Module | Role |
|--------|------|
| `Blackboex.FlowAgent` | Facade — `start/3` delegates to `Blackboex.Agents.Engine.start/5` with the `Blackboex.Agents.Adapters.Flow` adapter. |
| `Blackboex.Agents.Adapters.Flow` | The single flow-specific seam (`@behaviour Blackboex.Agents.Adapter`). subject_type `:flow`, 10-min timeout, authorize = org-ownership **+ definition-size pre-flight** (`:definition_too_large`/`:definition_invalid`), `load_subject` via `Flows.get_flow/2`, `build_run_args` (generate/edit; empty `input`), `run_pipeline` (reads the definition **fresh** → `DefinitionPipeline.run` → normalizes explain to carry `:summary`), `apply_result` (an edit becomes a proposal; explain → no-op), and the `:definition`/`:explain` streaming `parse_stream_chunk/2`. |
| `FlowAgent.Fix` | "Fix with AI": the prompt with what failed, the test of the proposal and its verdict. |
| `FlowAgent.DefinitionPipeline` | The call, through `Agents.SingleCall`. Classifies the answer via `DefinitionParser`, runs `AutoLayout`, and checks the definition as the activation does (`FlowExecutor.Check`). The model corrects what is wrong, at most twice. A definition with the right structure that still cannot run is a proposal that says "It cannot run yet" and why. Returns `%{kind: :edit, definition, summary}` or `%{kind: :explain, answer}`. |
| `FlowAgent.Proof` | Tries a flow that can run, before the proposal. Another call writes examples from the request and from what goes in and out of the flow, never from how it works. They run as tests of the kind `fix`, with the answers of the outside that the example has, so nothing outside is called. When something differs the model sees what came in each step, and corrects the flow (at most twice, and only while it gets better) or says why it is right. The summary says how many examples passed and what the AI assumed. `cases/1` makes cases of `Quality` with the ones that passed: they go in the proposal, and `accept_proposal/3` saves them. With differences left the result has `partial: true`. Questions, flows that cannot run, and "Fix with AI" skip it. |
| `FlowAgent.DefinitionParser` | Classifies an LLM response: `~~~json` fence → `{:edit, definition, summary}`; bare prose → `{:explain, answer}`. A JSON that is cut or not valid is an error, never an explanation. |
| `FlowAgent.AutoLayout` | Places the nodes of generated/edited definitions: each one after the longest way to it. |
| `FlowAgent.Prompts` | System + user prompts (`:generate`/`:edit`), CommonMark-aware, `LLM.PromptSanitizer` over `definition_before`/message/history. |

The generic runtime (`Agents.Engine`, `Agents.KickoffWorker`, `Agents.Session`,
`Agents.ChainRunner`, `Agents.StreamManager`, `Agents.Topics`) is shared with
every other migrated family — see `lib/blackboex/agents/AGENTS.md`.

## edit vs explain — the defining distinction

The LLM (not the run_type) decides: a fenced JSON response is an **edit**, bare
prose is an **explain**.

| | edit | explain |
|---|---|---|
| pipeline result | `%{kind: :edit, definition, summary, ...}` | `%{kind: :explain, answer, ...}` |
| adapter normalization | (already has `:summary`) | adds `summary: answer` |
| `apply_result/2` | `Flows.update_definition/3` with the origin `ai`, when a person accepts the proposal | no-op (`{:ok, :no_artifact}`) |
| unified `output` jsonb | `%{kind: :edit, definition}` | `%{kind: :explain, answer}` |
| `:agent_run_completed` result | carries `definition` → LiveView reloads canvas | carries `answer` → LiveView shows message, no reload |
| stream deltas | `kind: :definition` | `kind: :explain` |

## Public API

| Function | Signature | Returns | Description |
|----------|-----------|---------|-------------|
| `start/3` | `(Flow.t(), scope(), term()) :: {:ok, Oban.Job.t()} \| {:error, :invalid_message \| :empty_message \| :message_too_long \| :unauthorized \| :agent_busy \| :definition_too_large \| :definition_invalid \| term()}` | Enqueued Oban job or stable error | Delegates to `Agents.Engine`; the adapter authorizes (org + size), picks run type, enqueues `Agents.KickoffWorker` on `:agents`. |
| `fix/2` | `(FlowExecution.t(), scope()) :: {:ok, Oban.Job.t()} \| {:error, term()}` | Enqueued job | Asks for a fix of the flow of an execution that failed |
| `fix_message/1` | `(FlowExecution.t()) :: String.t()` | The request, as the chat shows it | |
| `test_fix/2` | `(FlowExecution.t(), definition) :: {:ok, FlowExecution.t()} \| {:error, term()}` | The test | Runs it with the input that failed |
| `review_fix/1` | `(ArtifactProposal.t()) :: Fix.review() \| nil` | What failed, the test and the verdict | `nil` when the proposal is not a fix |

`scope` is `%{user: %{id: term()}, organization: %{id: term()}}`.

## Fix with AI

A fix is a run of this agent with `"failed_execution_id"` in its `input`. The model gets the error,
the input and what each step did, as untrusted data. When it proposes a change, the adapter tests it
at once with the input that failed (`FlowExecutor.test_fix/2`), and the editor opens the review.

- A person always approves. Nothing is applied by itself.
- The test never repeats a call to the outside. A person can allow one: `FlowExecutor.allow_call/2`.
- The test is found by its definition, so a proposal that a person changes is "not tested".
- When the problem is outside the flow, the model explains it and proposes nothing.

## PubSub

One topic, `Topics.subject_topic(:flow, flow_id)`, with the messages of `Blackboex.Agents.Topics`
(see `agents/AGENTS.md`). The deltas have the kind `:definition` or `:explain`. `FlowLive.Edit` follows it with
`AgentChat.follow/3` in `mount`.

## Budgeting and safety

- Org-ownership IDOR check + a definition-size pre-flight (>100KB → `:definition_too_large`) in the adapter's `authorize/3`.
- Message validation (binary, trim, 10k cap) + missing-user `:unauthorized` from `Agents.Engine`.
- Session timeout **10 minutes**, with room for 2 corrections; unique-job on `subject_id` for 30s; `LLM.available?(project_id)` gate.
- `definition_before` is read **fresh** in `run_pipeline/3` (not in the run `input`/Oban args).
- A cancelled run (`:cancelled`) makes `Agents.ChainRunner` skip late persistence — late results never apply.
- `DefinitionPipeline` persists `llm_usage`; `Agents.ChainRunner` copies token/cost metrics into the run + conversation totals.

## Tests

- `Blackboex.Agents.Adapters.FlowTest` — the pure streaming fence parser (definition + explain).
- `Blackboex.FlowAgentIntegrationTest` (`@moduletag :integration`) — end-to-end on the unified runtime (start/3, edit happy path, explain answer-only path, failure, cancellation) with a `Mox`-stubbed `Blackboex.LLM.ClientMock`.
- `Blackboex.FlowAgent.FixTest` — the prompt, the test and the verdicts of a fix.
- `BlackboexWeb.FlowLive.ChatTest` — LiveView-level chat behavior.
- `FlowAgent.{AutoLayout,DefinitionParser,DefinitionPipeline,Prompts}Test` — reused pipeline units.

## Planning (plan-first, opt-in)

`Adapters.Flow` implements the optional `supports_planning?/0` + `plan_pipeline/3`
seam: a `:plan` run drafts a reviewable single-artifact `Plan` (subject `:flow`)
via `Blackboex.Agents.PlanGenerator` (it passes the `Jason`-encoded definition as
context) WITHOUT editing the flow. `FlowAgent.start/4` forwards `mode: :plan`; the
editor drawer renders the shared `<.plan_review_card>`/`<.plan_first_toggle>`. On
approval `Engine.approve_and_execute/4` runs the normal edit. See
`agents/AGENTS.md` → "Planning mode". LiveView coverage in `FlowLive.ChatTest`
("plan-first mode").
