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
| `Blackboex.Agents.Adapters.Page` | The single page-specific seam (`@behaviour Blackboex.Agents.Adapter`). subject_type `:page`, 3-minute timeout, org-ownership authorize, `load_subject` via `Pages.get_page/2`, `build_run_args` (generate/edit; empty `input`), `run_pipeline` (reads page content **fresh** from the DB → `ContentPipeline.run`), `apply_result` via `Pages.record_ai_edit/3`, and the markdown fence `parse_stream_chunk/2` (emits `kind: :content` deltas). The streaming parser records the outer fence delimiter so `~~~markdown` output can safely contain nested backtick code blocks without stopping the chat stream early. |
| `PageAgent.ContentPipeline` | Single guarded LLM call via `Blackboex.LLM.generate_text/2` or `stream_text/2`. No validation/fix loops. Streams when a `token_callback` is provided (built by `Agents.StreamManager`). Extracts markdown via `ContentParser` and returns token/cost metrics. |
| `PageAgent.ContentParser` | Extracts the first `~~~markdown` / `~~~md` / `~~~` (or backtick fallback) fence; picks up an optional `Summary:` line for `summary`. Tilde fence avoids ambiguity with nested ` ```elixir ` code blocks inside the page content. |
| `PageAgent.Prompts` | Dedicated system prompts (`:generate` and `:edit`) in English. Teaches the model to return CommonMark+GFM markdown, instructs preservation of tone/style on edit, and uses `LLM.PromptSanitizer` for `content_before`, user messages, and rendered history. |

The generic runtime (`Agents.Engine`, `Agents.KickoffWorker`, `Agents.Session`,
`Agents.ChainRunner`, `Agents.StreamManager`, `Agents.Topics`) is shared with
every other migrated family — see `lib/blackboex/agents/AGENTS.md`.

## Public API

| Function | Signature | Returns | Description |
|----------|-----------|---------|-------------|
| `start/3` | `(Page.t(), scope(), term()) :: {:ok, Oban.Job.t()} \| {:error, :invalid_message \| :empty_message \| :message_too_long \| :unauthorized \| :agent_busy \| term()}` | Enqueued Oban job or stable error | Delegates to `Agents.Engine`; the adapter validates input/scope, checks org ownership (IDOR), picks run type, and enqueues `Agents.KickoffWorker` on the `:agents` queue. |

`scope` is `%{user: %{id: term()}, organization: %{id: term()}}` — the standard
`Blackboex.Accounts.Scope` struct satisfies this.

## PubSub topics (unified)

| Topic | Messages |
|-------|----------|
| `Topics.subject_topic(:page, page_id)` = `"agent:subject:page:#{page_id}"` | `{:agent_run_started, %{run_id, subject_type, subject_id, run_type}}` |
| `Topics.run_topic(run_id)` = `"agent:run:#{run_id}"` | `{:agent_delta, %{run_id, kind: :content, delta}}`, `{:agent_run_completed, %{run_id, result: %{content, summary, ...}}}`, `{:agent_run_failed, %{run_id, reason}}` |

`PageLive.Edit` subscribes to the subject topic in `mount` and to the run topic
when it receives `:agent_run_started`.

## Prompt response contract

The LLM must respond with exactly one `~~~markdown ... ~~~` block (tilde fences
allow nested ` ```language ` code blocks inside). Everything outside the fence
is ignored for content extraction, but a `Summary: ...` line (if present)
becomes the run's `run_summary`. Failing to emit a fence yields an error
`"model response did not contain a markdown block"` and marks the run failed.

## Budgeting and safety

- IDOR check in the adapter's `authorize/3`: `page.organization_id` must equal `scope.organization.id`.
- Missing `scope.user.id` returns `{:error, :unauthorized}` and must not enqueue a job.
- Non-binary `message` payloads return `{:error, :invalid_message}`; binary messages are trimmed and capped at 10_000 chars (`Agents.Engine`).
- Session timeout: **3 minutes** (`adapter.timeout_ms/0`).
- Unique-job constraint on `subject_id` for 30s prevents double-click spam (`Agents.KickoffWorker`).
- `CircuitBreaker.allow?(:anthropic)` gates chain execution; on open, run fails.
- `ContentPipeline` persists `llm_usage` through `LLM.Operation`; `Agents.ChainRunner` copies returned token/cost metrics into the run (`output` jsonb) and conversation totals.
- A cancelled run (`status: :cancelled`) makes `Agents.ChainRunner` skip late success/failure persistence — late chain results must not update `page.content` after cancellation.
- Page content is read **fresh** in `run_pipeline/3` (not carried in the Oban args / run `input`) so a ~1MB page never bloats the queue and the LLM always sees the latest content.
- `Prompts.user_message/4` caps current content at 30k chars and neutralizes line-start `~~~` / ```` ``` ```` fences in current content, user messages, and history.

## Applying the edit

`Agents.Adapters.Page.apply_result/2` calls `Blackboex.Pages.record_ai_edit/3`,
which:
1. Validates the page belongs to the run's organization (defense-in-depth IDOR).
2. Updates `page.content` via `update_page/2` with the new markdown.

The `BlackboexWeb.PageLive.Edit` LiveView updates its `page` assign on the
`:agent_run_completed` broadcast.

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
