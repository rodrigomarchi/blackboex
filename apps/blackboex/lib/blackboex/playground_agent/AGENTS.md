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
| `Blackboex.Agents.Adapters.Playground` | The family seam: `subject_type :playground`, 10-min timeout, org-ownership `authorize/3`, `load_subject/1` (`Playgrounds.get_playground/2`), `build_run_args/3` (generate/edit + `code_before` in `input`), `run_pipeline/3` (calls `CodePipeline`), `apply_result/2` (creates/links a pending `ArtifactProposal`), and the streaming (`kind: :code`, or `:explain` for an answer). |
| `PlaygroundAgent.CodePipeline` | The call, through `Agents.SingleCall`. The code is checked as the Executor does before it runs, and the model corrects what is refused, at most twice. `Agents.TextAnswer` reads the answer: the whole code, edits of a part, or the answer to a question (`%{kind: :explain, summary}`, without a proposal). Then `Executor.rehearse/1` runs it when it reaches nothing outside, and the model corrects code that stops. Code that still stops is a proposal that says it. |
| `PlaygroundAgent.CodeParser` | Takes the code with `LLM.Block.code/1`, which ends where it parses, also with fences in a `@doc`. |
| `PlaygroundAgent.Project` | `describe/1`: the tables, the active flows, the published APIs and the names of the env vars, for the prompt and the plan. `last_run/2`: how the last run of exactly this code ended, so the AI can repair it. |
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

## PubSub

One topic, `Topics.subject_topic(:playground, playground_id)`, with the messages of
`Blackboex.Agents.Topics` (see `agents/AGENTS.md`). The deltas have the kind `:code` or `:explain`.
`PlaygroundLive.Edit` follows it with `AgentChat.follow/3` in `mount`.

## Safety / budgeting

- Validation (`:invalid_message`/`:empty_message`/`:message_too_long`),
  org-ownership authorization, and `:agent_busy` (one run at a time) all
  live in the `Engine` + adapter now.
- Session timeout 10 min (`adapter.timeout_ms()`); kills the async task before
  failing the run. `LLM.available?(project_id)` gates execution.
- `CodePipeline` persists `llm_usage` via `LLM.Operation`; `ChainRunner` copies
  token/cost metrics into the run + conversation totals (run `output` jsonb holds
  the generated code).
- Cancellation: `Agents.Engine.cancel/1` sets status `:cancelled` (event `:canceled`) and stops
  the work; `ChainRunner` skips late results for runs that ended.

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
