# AI Agent Editing Hardening - Phase 02: Agent Entrypoints and Lifecycle

## Goal

Make API, Page, Flow, Playground, and Project agents consistent at their public boundaries: authorization, message limits, busy handling, timeout cleanup, and cancellation semantics.

## Problem

The artifact agents do not enforce the same safety rules at their public facades.

Current verified references:

- `apps/blackboex/lib/blackboex/page_agent.ex`
  - `start/3` trims/validates empty messages.
  - enforces a 10,000 character message limit.
  - verifies organization ownership.
  - maps Oban unique conflicts to `{:error, :agent_busy}`.
- `apps/blackboex/lib/blackboex/flow_agent.ex`
  - validates empty and oversized messages.
  - verifies organization ownership.
  - passes `definition_before` in Oban args.
  - returns raw `Oban.insert/1` result and does not map conflicts to `:agent_busy`.
- `apps/blackboex/lib/blackboex/playground_agent.ex`
  - validates only empty messages.
  - does not verify organization ownership at the facade.
  - has no message length check.
  - returns raw `Oban.insert/1` result.
- `apps/blackboex/lib/blackboex/agent.ex`
  - `start_generation/3` and `start_edit/3` accept `Api.t()` plus `user_id`, not a scope.
  - do not validate empty or oversized messages.
  - do not verify scope ownership.
  - do not map Oban conflicts to `:agent_busy`.
  - `start_edit/3` serializes `current_files` into Oban args.
- `apps/blackboex/lib/blackboex/agent/kickoff_worker.ex`
  - reads `current_code` and `current_tests` from args, not `current_files`.
- Timeout cleanup:
  - PageAgent stores `task_pid` and kills it on timeout.
  - API Agent, FlowAgent, and PlaygroundAgent store only `task_ref` and do not kill the async task on timeout.

The result is inconsistent UX and several defense-in-depth gaps.

## Proposed Solution

Standardize public agent facade behavior.

Rules for every artifact agent facade:

- Accept a scope-like argument that includes user and organization.
- Verify the artifact belongs to the scope organization before enqueueing.
- Trim messages.
- Reject empty messages.
- Reject messages above a shared limit unless a context has a documented stricter limit.
- Normalize Oban unique conflicts to `{:error, :agent_busy}`.
- Avoid placing large current artifact snapshots in Oban args unless the worker actually needs them.
- Return stable error atoms that LiveViews can map to user-safe messages.

Lifecycle rules for every session:

- Store both `task_ref` and `task_pid`.
- Cancel the timer on success, failure, and DOWN.
- Kill the task process on timeout.
- Add durable cancellation:
  - A cancel action marks the run canceled.
  - Sessions check cancellation before applying durable edits.
  - UI cancel calls the backend, not only local assigns.

## TDD Plan

Write these tests first.

### API Agent Facade Tests

Add or extend tests under `apps/blackboex/test/blackboex/agent/`.

- `start_edit/3` or the new scoped variant rejects empty messages.
- It rejects messages above the configured limit.
- It rejects an API outside the scope organization.
- It maps a second concurrent edit to `{:error, :agent_busy}`.
- It no longer stores `current_files` in `Oban.Job.args`.
- Existing project-dispatched API jobs still work after signature migration.

### FlowAgent Tests

Extend `apps/blackboex/test/blackboex/flow_agent_test.exs`.

- A second concurrent message returns `{:error, :agent_busy}`.
- Oban conflicts are not reported as successful starts.
- Oversized definition behavior remains unchanged.

### PlaygroundAgent Tests

Extend `apps/blackboex/test/blackboex/playground_agent_integration_test.exs` or add a focused facade test.

- A playground from another organization returns `:unauthorized` or `:forbidden`.
- Oversized messages are rejected.
- A second concurrent message returns `:agent_busy`.
- Valid scoped start still enqueues `Blackboex.PlaygroundAgent.KickoffWorker`.

### Timeout Tests

Add tests mirroring the current PageAgent behavior.

- API Agent timeout kills the task pid.
- FlowAgent timeout kills the task pid.
- PlaygroundAgent timeout kills the task pid.
- The run is marked failed with timeout summary.
- No late task result can apply an edit after timeout.

### Cancellation Tests

- Canceling a running API/Page/Flow/Playground run marks it canceled.
- A canceled run does not apply changes if the LLM task returns later.
- LiveView cancel calls the backend and displays a user-safe status.

## Implementation Steps

1. Introduce a small shared convention, not necessarily a shared module, for facade validation:
   - `trim_message`
   - max message size
   - scope authorization
   - Oban conflict mapping
2. Update `Blackboex.Agent` API facade to use scope-based authorization.
3. Update callers:
   - API LiveView
   - ProjectAgent dispatch path
   - tests and fixtures
4. Remove unused `current_files` from API edit Oban args unless a worker is changed to consume it intentionally.
5. Update FlowAgent and PlaygroundAgent conflict handling.
6. Add `task_pid` to API, FlowAgent, and PlaygroundAgent session state.
7. Port PageAgent timeout cleanup pattern to the other sessions.
8. Add run cancellation functions in the relevant conversation contexts.
9. Wire LiveView cancel events to durable cancellation.
10. Update AGENTS docs for any changed public facade signature.

## Acceptance Criteria

- Every public agent start path enforces scope ownership.
- Every public agent start path has stable empty/too-long/busy errors.
- No timeout leaves an async LLM task running.
- User cancellation has backend effect.
- No large unused artifact snapshot is stored in Oban args.
- Targeted tests fail before implementation and pass after it.
