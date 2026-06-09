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
| `Blackboex.Agents.Adapters.Flow` | The single flow-specific seam (`@behaviour Blackboex.Agents.Adapter`). subject_type `:flow`, 3-min timeout, authorize = org-ownership **+ definition-size pre-flight** (`:definition_too_large`/`:definition_invalid`), `load_subject` via `Flows.get_flow/2`, `build_run_args` (generate/edit; empty `input`), `run_pipeline` (reads the definition **fresh** → `DefinitionPipeline.run` → normalizes explain to carry `:summary`), `apply_result` (edit → `Flows.record_ai_edit`; explain → no-op), and the `:definition`/`:explain` streaming `parse_stream_chunk/2`. |
| `FlowAgent.DefinitionPipeline` | Single guarded LLM call. Builds prompts, streams tokens (sink from `Agents.StreamManager`), classifies the response via `DefinitionParser`, runs `AutoLayout`, validates via `BlackboexFlow`. Returns `%{kind: :edit, definition, summary, ...}` or `%{kind: :explain, answer, ...}`. |
| `FlowAgent.DefinitionParser` | Classifies an LLM response: `~~~json` fence → `{:edit, definition, summary}`; bare prose → `{:explain, answer}`. |
| `FlowAgent.AutoLayout` | BFS auto-placement of node positions for generated/edited definitions. |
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
| `apply_result/2` | `Flows.record_ai_edit/3` | no-op (`{:ok, :no_artifact}`) |
| unified `output` jsonb | `%{kind: :edit, definition}` | `%{kind: :explain, answer}` |
| `:agent_run_completed` result | carries `definition` → LiveView reloads canvas | carries `answer` → LiveView shows message, no reload |
| stream deltas | `kind: :definition` | `kind: :explain` |

## Public API

| Function | Signature | Returns | Description |
|----------|-----------|---------|-------------|
| `start/3` | `(Flow.t(), scope(), term()) :: {:ok, Oban.Job.t()} \| {:error, :invalid_message \| :empty_message \| :message_too_long \| :unauthorized \| :agent_busy \| :definition_too_large \| :definition_invalid \| term()}` | Enqueued Oban job or stable error | Delegates to `Agents.Engine`; the adapter authorizes (org + size), picks run type, enqueues `Agents.KickoffWorker` on `:agents`. |

`scope` is `%{user: %{id: term()}, organization: %{id: term()}}`.

## PubSub topics (unified)

| Topic | Messages |
|-------|----------|
| `Topics.subject_topic(:flow, flow_id)` = `"agent:subject:flow:#{flow_id}"` | `{:agent_run_started, %{run_id, subject_type, subject_id, run_type}}` |
| `Topics.run_topic(run_id)` = `"agent:run:#{run_id}"` | `{:agent_delta, %{run_id, kind: :definition \| :explain, delta}}`, `{:agent_run_completed, %{run_id, result}}`, `{:agent_run_failed, %{run_id, reason}}` |

`FlowLive.Edit` subscribes to the subject topic in `mount` and to the run topic
when it receives `:agent_run_started`.

## Budgeting and safety

- Org-ownership IDOR check + a definition-size pre-flight (>100KB → `:definition_too_large`) in the adapter's `authorize/3`.
- Message validation (binary, trim, 10k cap) + missing-user `:unauthorized` from `Agents.Engine`.
- Session timeout **3 minutes**; unique-job on `subject_id` for 30s; `CircuitBreaker.allow?(:anthropic)` gate.
- `definition_before` is read **fresh** in `run_pipeline/3` (not in the run `input`/Oban args).
- A cancelled run (`:cancelled`) makes `Agents.ChainRunner` skip late persistence — late results never apply.
- `DefinitionPipeline` persists `llm_usage`; `Agents.ChainRunner` copies token/cost metrics into the run + conversation totals.

## Tests

- `Blackboex.Agents.Adapters.FlowTest` — the pure streaming fence parser (definition + explain).
- `Blackboex.FlowAgentIntegrationTest` (`@moduletag :integration`) — end-to-end on the unified runtime (start/3, edit happy path, explain answer-only path, failure, cancellation) with a `Mox`-stubbed `Blackboex.LLM.ClientMock`.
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
