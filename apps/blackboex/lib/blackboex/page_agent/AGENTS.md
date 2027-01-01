# PageAgent

AI chat agent dedicated to Pages. Generates or edits the markdown content of a
`Blackboex.Pages.Page`. **Migrated onto the unified `Blackboex.Agents` runtime**
(`agent_conversations`/`agent_runs`/`agent_events` via `Blackboex.AgentConversations`).
`Blackboex.PageAgent` is now a thin facade; the generic engine owns persistence,
streaming, lifecycle, and PubSub. The only page-specific code is the adapter +
the reused content pipeline.

## Modules

| Module | Role |
|--------|------|
| `Blackboex.PageAgent` | Facade — `start/3` delegates to `Blackboex.Agents.Engine.start/5` with the `Blackboex.Agents.Adapters.Page` adapter. |
| `Blackboex.Agents.Adapters.Page` | The single page-specific seam (`@behaviour Blackboex.Agents.Adapter`). subject_type `:page`, 10-minute timeout, org-ownership authorize, `load_subject` via `Pages.get_page/2`, `build_run_args` (generate/edit; empty `input`), `run_pipeline` (reads page content **fresh** from the DB → `ContentPipeline.run`), `apply_result` (creates a pending `ArtifactProposal`, or nothing for the answer to a question), and the streaming (`kind: :content` for a page, `:explain` for an answer; edits are not shown). |
| `PageAgent.ContentPipeline` | The call, through `Agents.SingleCall`. `Agents.TextAnswer` reads the answer. What cannot be used goes back to the model, at most twice. Returns `%{content, summary}` or `%{kind: :explain, summary}`. |
| `PageAgent.ContentParser` | Takes the `~~~markdown` / `~~~md` / `~~~` block (or the one with backticks) with `LLM.Block`, which keeps the fences inside. |
| `PageAgent.Prompts` | Dedicated system prompts (`:generate` and `:edit`) in English. CommonMark+GFM markdown, diagrams, never invent facts, and the format of `Agents.TextAnswer`; and uses `LLM.PromptSanitizer` for `content_before`, user messages, and rendered history. |

The generic runtime (`Agents.Engine`, `Agents.KickoffWorker`, `Agents.Session`,
`Agents.ChainRunner`, `Agents.StreamManager`, `Agents.Topics`) is shared with
every other migrated family — see `lib/blackboex/agents/AGENTS.md`.

## Public API

| Function | Signature | Returns | Description |
|----------|-----------|---------|-------------|
| `start/3` | `(Page.t(), scope(), term()) :: {:ok, Oban.Job.t()} \| {:error, :invalid_message \| :empty_message \| :message_too_long \| :unauthorized \| :agent_busy \| term()}` | Enqueued Oban job or stable error | Delegates to `Agents.Engine`; the adapter validates input/scope, checks org ownership (IDOR), picks run type, and enqueues `Agents.KickoffWorker` on the `:agents` queue. |

`scope` is `%{user: %{id: term()}, organization: %{id: term()}}` — the standard
`Blackboex.Accounts.Scope` struct satisfies this.

## PubSub

One topic, `Topics.subject_topic(:page, page_id)`, with the messages of `Blackboex.Agents.Topics`
(see `agents/AGENTS.md`). The deltas have the kind `:content` or `:explain`. `PageLive.Edit` follows it with
`AgentChat.follow/3` in `mount`.

## Prompt response contract

The one of `Agents.TextAnswer`: a `~~~markdown` block with the whole page (tildes, so the page can have
blocks with backticks), or SEARCH/REPLACE edits of the lines that change, and then a `Summary:` line. Or
`Answer:` and a text, for a question: the run ends without a proposal.

## Budgeting and safety

- IDOR check in the adapter's `authorize/3`: `page.organization_id` must equal `scope.organization.id`.
- Missing `scope.user.id` returns `{:error, :unauthorized}` and must not enqueue a job.
- Non-binary `message` payloads return `{:error, :invalid_message}`; binary messages are trimmed and capped at 10_000 chars (`Agents.Engine`).
- Session timeout: **10 minutes** (`adapter.timeout_ms/0`).
- Unique-job constraint on `subject_id` for 30s prevents double-click spam (`Agents.KickoffWorker`).
- `LLM.available?(project_id)` gates chain execution; on open, run fails.
- `ContentPipeline` persists `llm_usage` through `LLM.Operation`; `Agents.ChainRunner` copies returned token/cost metrics into the run (`output` jsonb) and conversation totals.
- A cancelled run (`status: :cancelled`) makes `Agents.ChainRunner` skip late success/failure persistence — late chain results must not update `page.content` after cancellation.
- Page content is read **fresh** in `run_pipeline/3` (not carried in the Oban args / run `input`) so a ~1MB page never bloats the queue and the LLM always sees the latest content.
- The current content is always whole and exact (`PromptSanitizer.block/3`). Above 200,000 characters the run ends with a clear reason, before any call. User messages and history are capped and neutralized.

## Applying the edit

`Agents.Adapters.Page.apply_result/2` only creates the `ArtifactProposal`. `PageLive.Edit` shows the lines that
change, or the whole page, and accepting it writes the page with `Pages.record_ai_edit/3`, which checks the
organization again.

## Tests

- `Blackboex.Agents.Adapters.PageTest` — the pure streaming fence parser.
- `Blackboex.PageAgentIntegrationTest` (`@moduletag :integration`) — end-to-end
  on the unified runtime with a `Mox`-stubbed `Blackboex.LLM.ClientMock`
  (start/3 dispatch, happy path, no-block failure, cancellation, apply failure).
- `BlackboexWeb.PageLive.EditChatTest` — LiveView-level chat behavior.
- `PageAgent.{ContentParser,ContentPipeline,Prompts}Test` — reused pipeline units.

## Planning (plan-first, opt-in)

`Adapters.Page` implements the optional `supports_planning?/0` + `plan_pipeline/3`
seam: a `:plan` run drafts a reviewable single-artifact `Plan` (subject `:page`)
via `Blackboex.Agents.PlanGenerator` (passing the page's current `content` as
context) WITHOUT editing the page. `PageAgent.start/4` forwards `mode: :plan`; the
editor renders the shared `<.plan_review_card>`/`<.plan_first_toggle>`. On approval
`Engine.approve_and_execute/4` runs the normal edit. See `agents/AGENTS.md` →
"Planning mode". LiveView coverage in `PageLive.EditChatTest` ("plan-first mode").
