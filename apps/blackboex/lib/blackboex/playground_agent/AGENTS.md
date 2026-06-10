# PlaygroundAgent

AI chat agent that generates or edits the single-file Elixir script of a
`Blackboex.Playgrounds.Playground`. As of the agent unification, the Playground
family runs on the shared `Blackboex.Agents` runtime and persists through
`Blackboex.AgentConversations` (the unified `agent_*` tables). There is no longer
a bespoke Playground runtime or conversation context.

## Modules

| Module | Role |
|--------|------|
| `Blackboex.PlaygroundAgent` | Thin facade — `start/3` delegates to `Blackboex.Agents.Engine.start(Blackboex.Agents.Adapters.Playground, …)`. |
| `Blackboex.Agents.Adapters.Playground` | The family seam: `subject_type :playground`, 3-min timeout, org-ownership `authorize/3`, `load_subject/1` (`Playgrounds.get_playground/2`), `build_run_args/3` (generate/edit + `code_before` in `input`), `run_pipeline/3` (calls `CodePipeline`), `apply_result/2` (creates/links a pending `ArtifactProposal`), and the ```elixir fence parser (`parse_stream_chunk/2`). |
| `PlaygroundAgent.CodePipeline` | Single guarded LLM call (`LLM.generate_text/2` / `stream_text/2`); streams via the `token_callback` (the `Agents.StreamManager` sink) and flushes via `Agents.StreamManager.flush_remaining/1`. Extracts code via `CodeParser`. Unchanged by the unification except the StreamManager alias. |
| `PlaygroundAgent.CodeParser` | Extracts the first ```` ```elixir/```ex/``` ```` fence; picks up an optional `Summary:` line. |
| `PlaygroundAgent.Prompts` | Dedicated `:generate`/`:edit` system prompts (sandbox allowlist, helpers, forbidden constructs, fence/cap sanitization). |

The generic runtime (Engine, KickoffWorker, Session, ChainRunner, StreamManager,
Topics) lives under `Blackboex.Agents` — see `agents/AGENTS.md`.

## Flow

`PlaygroundAgent.start/3` → `Agents.Engine.start/5` → `:agents` Oban queue →
`Agents.KickoffWorker` (get-or-create conversation, create run, seq-0
`user_message`, `:agent_run_started`) → `Agents.Session` → `Agents.ChainRunner`
→ `Adapters.Playground.run_pipeline` (`CodePipeline`) →
`Adapters.Playground.apply_result` (pending `ArtifactProposal`) →
`AgentConversations.complete_run` + `:agent_run_completed`. The LiveView shows
the generated code in the editor shell with the shared `ArtifactReviewBar`;
accepting the proposal persists it through `ArtifactProposals.accept_proposal/3`.

## PubSub (unified — `Blackboex.Agents.Topics`)

| Topic | Messages |
|-------|----------|
| `agent:subject:playground:#{playground_id}` | `{:agent_run_started, %{run_id, subject_type, subject_id, run_type}}` |
| `agent:run:#{run_id}` | `{:agent_delta, %{run_id, kind: :code, delta}}`, `{:agent_run_completed, %{run_id, result}}`, `{:agent_run_failed, %{run_id, reason}}` |

`PlaygroundLive.Edit` subscribes to the subject topic in `mount` and to the run
topic on `:agent_run_started`.

## Safety / budgeting

- Validation (`:invalid_message`/`:empty_message`/`:message_too_long`),
  org-ownership authorization, and `:agent_busy` (unique `[subject_id]` 30s) all
  live in the `Engine` + adapter now.
- Session timeout 3 min (`adapter.timeout_ms()`); kills the async task before
  failing the run. `CircuitBreaker.allow?(:anthropic)` gates execution.
- `CodePipeline` persists `llm_usage` via `LLM.Operation`; `ChainRunner` copies
  token/cost metrics into the run + conversation totals (run `output` jsonb holds
  the generated code).
- Cancellation: `AgentConversations.cancel_run/1` sets status `:cancelled` (event
  `:canceled`); `ChainRunner` skips late results for cancelled runs.

## Tests

- `Blackboex.PlaygroundAgent.{CodeParser,CodePipeline,Prompts}Test` — surviving units.
- `Blackboex.Agents.Adapters.PlaygroundTest` — the fence stream parser.
- `Blackboex.PlaygroundAgentIntegrationTest` (`@moduletag :integration`) — e2e via
  the unified runtime (start → drain → pending proposal + run completed +
  broadcast), plus `Agents.ChainRunner` + adapter failure/cancellation paths and
  Session timeout.

## Planning (plan-first, opt-in)

`Adapters.Playground` implements the optional `supports_planning?/0` +
`plan_pipeline/3` seam: a `:plan` run drafts a reviewable single-artifact `Plan`
(subject `:playground`) via `Blackboex.Agents.PlanGenerator` (passing the current
`code` as context) WITHOUT editing the playground. `PlaygroundAgent.start/4`
forwards `mode: :plan`; the editor renders the shared `<.plan_review_card>`/
`<.plan_first_toggle>`. On approval `Engine.approve_and_execute/4` runs the normal
generate/edit. See `agents/AGENTS.md` → "Planning mode". LiveView coverage in
`PlaygroundLive.EditChatTest` ("plan-first mode").
