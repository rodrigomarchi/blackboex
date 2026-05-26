# AI Agent Editing Hardening - Phase 06: Events, Concurrency, and Observability

## Goal

Make conversation/event persistence robust under concurrent workers, retries, and recovery, while improving auditability of AI edits.

## Problem

Event sequence numbers and conversation creation are not race-safe everywhere.

Current verified references:

- `apps/blackboex/lib/blackboex/conversations.ex`
  - `get_or_create_conversation/3` does a `Repo.get_by/2` followed by insert without unique-race recovery.
  - `next_sequence/1` returns an event count.
- `apps/blackboex/lib/blackboex/page_conversations.ex`
  - `get_or_create_active_conversation/3` has race recovery for active page conversations.
  - `append_event/2` uses `Map.put_new_lazy(:sequence, fn -> next_sequence(run_id) end)`.
- `apps/blackboex/lib/blackboex/flow_conversations.ex`
  - `get_or_create_active_conversation/3` has race recovery for active flow conversations.
  - `append_event/2` uses `Map.put_new_lazy(:sequence, fn -> next_sequence(run_id) end)`.
- `apps/blackboex/lib/blackboex/playground_conversations.ex`
  - `get_or_create_active_conversation/3` does not include the race recovery pattern used by PageConversations.
  - `append_event/2` uses `next_sequence(run_id)`.
- `apps/blackboex/lib/blackboex/project_conversations.ex`
  - `get_or_create_active_conversation/2` has race recovery for active project conversations.
  - `append_event/2` uses `next_sequence(run_id)`.

Using `COUNT(*)` to choose the next sequence is fragile when multiple processes append events for the same run. The architecture often expects a single writer, but timeouts, streaming, failure handling, ProjectAgent recovery, and retries can overlap.

## Proposed Solution

Make append-event operations atomic and consistent across conversation contexts.

Preferred options, in order:

1. Add a run-level event counter updated in the same transaction as event insert.
2. Use a database sequence or per-run counter table.
3. If schema changes are too large, add retry-on-unique-conflict around event insert as an interim step.

Conversation creation:

- Port the PageConversations race recovery pattern to API Conversations and PlaygroundConversations.
- Keep FlowConversations and ProjectConversations race recovery covered by tests so regressions are caught.

Observability:

- Every AI-applied edit should have an audit trail linking:
  - user
  - organization
  - project
  - artifact
  - run id
  - proposal id if applicable
  - accepted/rejected/canceled status
- UI-facing errors should be generic; logs should keep sanitized technical detail.

## TDD Plan

Write concurrency tests before implementation.

### Event Sequence Tests

For each conversation context:

- Concurrent appends to the same run create contiguous unique sequence numbers.
- No append fails with a unique sequence collision.
- Event ordering by sequence is deterministic.

Contexts to cover:

- `Blackboex.Conversations`
- `Blackboex.PageConversations`
- `Blackboex.FlowConversations`
- `Blackboex.PlaygroundConversations`
- `Blackboex.ProjectConversations`

### Conversation Creation Race Tests

- Two concurrent API `get_or_create_conversation/3` calls return the same conversation.
- Two concurrent Playground `get_or_create_active_conversation/3` calls return the same conversation.
- Existing Page race recovery remains green.
- Add Flow/Project coverage if their active-conversation creation can race.

### Recovery and Retry Tests

- A timeout event and a late task result cannot corrupt event sequencing.
- ProjectAgent RecoveryWorker terminal event append does not collide with PlanRunnerWorker append.
- Oban retry of a worker does not create duplicate user-message event rows for the same run, or duplicates are explicitly handled.

### Observability Tests

- Accepting an API edit proposal records an event containing proposal id and version id.
- Rejecting an API edit proposal records an event containing proposal id.
- Canceling a run records a cancellation event.
- UI error messages do not include raw inspected exceptions.

## Implementation Steps

1. Choose the event sequencing strategy.
2. Implement the strategy in one context first, preferably `Conversations`, with tests.
3. Port the same implementation to Page, Flow, Playground, and Project conversation contexts.
4. Add race-safe get-or-create helpers where missing.
5. Ensure append functions keep their public facade shape where possible.
6. Add audit events for proposal accept/reject/cancel flows introduced in earlier phases.
7. Review LiveViews for raw `inspect(reason)` exposure to users.
8. Update docs/gotchas if a new event sequencing invariant is adopted.

## Acceptance Criteria

- Concurrent event appends do not collide.
- Get-or-create conversation helpers are race-safe across all agent contexts.
- Proposal accept/reject/cancel actions leave durable, queryable events.
- Recovery workers do not create normal-path sequence failures.
- Existing conversation timeline UI remains compatible with event ordering.
