# AGENTS.md — AgentConversations Context

The unified conversation model replacing the per-agent tables
(`conversations`/`runs`/`events` + the `page_`/`flow_`/`playground_`
variants).

> Status: COMPLETE. The api/flow/page/playground families persist here and run
> on the unified `Blackboex.Agents` runtime. The project-level agent was removed.

## Public API (facade)

Everything is addressed by a `subject` —
`%{type: :api|:flow|:page|:playground, id, organization_id, project_id}`.

- Conversations: `get_or_create_active_conversation/1` (TOCTOU-safe),
  `start_new_conversation/1`, `archive_active_conversation/1`, `get_conversation/1`,
  `get_active_conversation/1`, `increment_conversation_stats/2`.
- Runs: `create_run/1`, `get_run/1`, `get_run!/1`,
  `mark_run_running/1`, `complete_run/2`, `fail_run/2`, `cancel_run/1` (FOR UPDATE
  lock; terminal-state safe; appends a `:canceled` event),
  `touch_run/1` (liveness), `list_stale_runs/1`, `list_runs/2`, `get_active_run/2` (the run
  of a subject that did not end). To cancel from a screen use `Agents.Engine.cancel/1`, which
  also stops the work.
- Events: `append_event/2` (assigns `sequence` under a run-row `FOR UPDATE` lock),
  `list_events/2`,
  `list_active_conversation_events/2` (the last ones, oldest first; `:limit`, `:types`), `thread_history/2` (what the
  model reads: the last messages, and if a request was stopped, failed or had its change rejected).

Query builders live in `AgentConversationQueries` (pure, no `Repo`).

## Fixtures (`AgentConversationsFixtures`, auto-imported via Data/ConnCase)

`agent_conversation_fixture/1` (defaults to an api subject), `agent_run_fixture/1`,
`agent_event_fixture/1`.

## Schemas (`lib/blackboex/agent_conversations/`)

| Module | Table | Notes |
|--------|-------|-------|
| `AgentConversation` | `agent_conversations` | 1 active per subject (partial unique idx) |
| `AgentRun` | `agent_runs` | denormalized `subject_type`/`subject_id`; variant payload in `input`/`output` jsonb |
| `AgentEvent` | `agent_events` | append-only (no `updated_at`); superset of all tool/delta fields |

All three: `use Ecto.Schema` (NOT `Blackboex.Schema`, which is an embedded-DTO
wrapper), binary_id PK, `@foreign_key_type :binary_id`. `user_id` on `agent_runs`
is `type: :id` (bigint).

## Polymorphism with integrity

`agent_conversations` has one typed nullable FK per artifact subject
(`api_id`/`flow_id`/`page_id`/`playground_id`, all `ON DELETE CASCADE`) + the
owning project (`project_id`).
`subject_id` is a **STORED generated column** =
`COALESCE(api_id, flow_id, page_id, playground_id)`, exposed as
`field :subject_id, Ecto.UUID, read_after_writes: true` — never cast. The
`agent_conversations_subject_match` CHECK guarantees exactly one subject coherent
with `subject_type`.

## Enums (`Ecto.Enum` + DB CHECK backstop)

| Field | Values | DB CHECK |
|-------|--------|----------|
| `subject_type` | api, flow, page, playground | `agent_runs_subject_type_check` on runs; conversations covered by `agent_conversations_subject_match` |
| conversation `status` | active, archived | `agent_conversations_status_chk` |
| run `status` | pending, running, completed, failed, cancelled, partial | `agent_runs_status_chk` |
| run `run_type` | generation, edit, test_only, doc_only, generate, plan, execute | `agent_runs_run_type_check` |
| event `event_type` | cross-family artifact-agent superset (user_message, system_message, assistant_message, tool_call, tool_result, code_snapshot, guardrail_trigger, error, status_change, plan_drafted, completed, failed, canceled, content_delta, definition_delta, code_delta, etc.) | `agent_events_event_type_check` |
| event `role` (nullable) | user, assistant, system, tool | `agent_events_role_check` |

Run `status` standardizes on `cancelled` (double-L, the API spelling); the old
project/page/flow/playground families used `canceled` — the future shims/adapters
map old → new. Event `event_type` keeps `canceled` (single-L), the spelling those
four families used for the terminal event.

## Invariants (must not regress)

- ≤ 1 **active** conversation per subject — `agent_conversations_unique_active`.
- `(run_id, sequence)` unique — `agent_events_run_sequence_idx`.
- `agent_runs.user_id` is `ON DELETE RESTRICT` (no deleting a user with live runs).
- `resource.organization_id == project.organization_id` — composite FK
  `(project_id, organization_id) → projects(id, organization_id)` on conversations
  and runs.
- Events immutable (no `updated_at`).

## Tests

- `Blackboex.AgentConversations.MigrationTest` — raw-SQL DB characterization
  (generated `subject_id`, subject_match CHECK, partial unique active,
  `(run_id, sequence)` unique, run_type/event_type/role CHECKs).
- `Blackboex.AgentConversations.SchemasTest` — pure changeset tests (Ecto.Enum
  casting, required fields, `subject_id` never cast).
