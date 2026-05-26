# AI Agent Editing Hardening - Phase 07: Production Audit Closure

## Goal

Close the production-readiness gaps found during the May 26 audit of the Phase 01-06 implementation.

## Audit Verdict

Phase 01-06 are not production-ready as currently implemented. The implementation contains several real hardening wins, but the current tests do not prove the core user-facing contract end to end. The highest-risk issue is API edit acceptance: accepting a proposal updates database files and versions, but it does not compile, re-register, or verify the live module used by HTTP invocation.

## Verified Gaps

### P0 - API Edit Accept Does Not Update Live Runtime

References:

- `apps/blackboex/lib/blackboex/apis/edit_proposals.ex:69`
- `apps/blackboex/lib/blackboex/agent/session/schema_registration.ex:40`
- `apps/blackboex_web/lib/blackboex_web/plugs/dynamic_api_router.ex:167`

`Apis.accept_edit_proposal/3` updates API metadata, upserts proposed files, creates a `chat_edit` version, resolves the proposal, and records an event. It does not compile proposed source, update `Apis.Registry`, run schema extraction, or preserve published runtime behavior.

`DynamicApiRouter` resolves a registered API from `Apis.Registry` first and only compiles from the database on registry miss. If the old module is already registered, accepting an edit can leave the endpoint serving stale code while the UI says "Change applied".

Required behavior:

- For compiled or published APIs, accept must compile the proposed source before committing live file changes.
- If compilation or schema extraction fails, leave live files and proposal state unchanged and return a stable error.
- On success, register the new module for both legacy and project-scoped routes.
- Preserve `"published"` status for already published APIs; do not demote them to `"compiled"`.
- Update extracted schema/example fields after successful compilation.
- Add an end-to-end test that invokes the API path before and after accept and proves the live HTTP behavior changed.

### P0 - Edit Runs Still Mutate Live Validation Metadata Before Accept

Reference:

- `apps/blackboex/lib/blackboex/agent/session.ex:179`

`Agent.Session.start_chain_execution/1` resets `api.validation_report` for every run. Phase 01 intended edit runs to leave live API state unchanged until accept/reject. `EventTranslator` avoids writing edit validation results, but the session still clears existing validation data before the user accepts.

Required behavior:

- Only reset live `validation_report` for generation runs, or write edit validation data only to proposal-local metadata.
- Add a regression where an API has an existing validation report, an edit run starts, and reject leaves that report unchanged.

### P0 - ProjectAgent Public Boundary Was Not Hardened

References:

- `apps/blackboex/lib/blackboex/project_agent.ex:29`
- `apps/blackboex_web/lib/blackboex_web/live/project_agent_live/index.ex:115`

Phase 02 covered project-level agents in the stated scope, but `ProjectAgent.start_planning/3` still accepts raw `Project.t()`, `User.t()`, and a binary message without a scope boundary, message trim/empty/size validation, membership authorization, or Oban conflict normalization.

The LiveView trims and blocks empty input, but the domain facade remains unsafe for direct callers and future integrations.

Required behavior:

- Introduce a scoped public facade, for example `start_planning(Project.t(), scope(), term())`.
- Validate malformed, empty, and too-long messages with stable errors.
- Require a current user and project membership through the domain access rules.
- Map `%Oban.Job{conflict?: true}` to `{:error, :agent_busy}`.
- Keep a compatibility wrapper only if existing callers need it, and make it delegate through the same authorization path.

### P1 - Page, Flow, and Playground Facades Still Have User Boundary Holes

References:

- `apps/blackboex/lib/blackboex/page_agent.ex:27`
- `apps/blackboex/lib/blackboex/page_agent.ex:70`
- `apps/blackboex/lib/blackboex/flow_agent.ex:101`
- `apps/blackboex/lib/blackboex/playground_agent.ex:77`

`PageAgent.start/3` has no non-binary message clause, so malformed input raises `FunctionClauseError`. `FlowAgent.start/3` can enqueue a job with `"user_id" => nil`. `PageAgent` and `PlaygroundAgent` can crash when authorization passes but the scope has no user.

Required behavior:

- All public agent entrypoints return stable errors for malformed messages and missing users.
- No kickoff worker is enqueued without a real `user_id`.
- Add focused tests for missing user and non-binary message inputs across Page, Flow, and Playground.

### P1 - API LLM Usage Is Attributed To API Owner, Not Run Caller

References:

- `apps/blackboex/lib/blackboex/agent/session/chain_runner.ex:25`
- `apps/blackboex/lib/blackboex/agent/code_pipeline.ex:335`

`Agent.Session.ChainRunner` does not pass the run caller into `CodePipeline`. `CodePipeline.operation_metadata/1` sets `user_id: api.user_id`. For edits or generations triggered by a collaborator, rate limiting, usage rows, and cost attribution are assigned to the API owner instead of the user who started the run.

Required behavior:

- Thread `state.user_id` into the API code pipeline LLM metadata.
- Keep owner attribution only where explicitly intended as artifact ownership metadata.
- Add a regression with an API owner and a different project member initiating an edit/generation; assert `llm_usage.user_id` and rate limit key use the initiator.

### P1 - API Event Sequence Is Not Enforced By The Database

References:

- `apps/blackboex/priv/repo/migrations/20260327133937_create_conversations.exs:105`
- `apps/blackboex/lib/blackboex/conversations/event.ex:72`

Page, Flow, Playground, and Project events have unique `(run_id, sequence)` indexes. API events only have a non-unique index and no changeset unique constraint. The append path now locks the run, but the database still allows duplicate API sequence rows through manual sequence input or future bypasses.

Required behavior:

- Add a migration that safely replaces the API events `(run_id, sequence)` index with a unique index.
- Add a changeset unique constraint.
- Decide whether `Conversations.append_event/1` should ignore caller-supplied `sequence` or reject duplicates explicitly.
- Add tests for duplicate sequence rejection and concurrent append safety.

### P1 - Project Planner Binary Errors Can Leak Raw Detail

References:

- `apps/blackboex/lib/blackboex/project_agent/kickoff_worker.ex:259`
- `apps/blackboex/lib/blackboex/llm/operation.ex:410`

Structured planner errors are normalized, but binary errors are persisted and broadcast as `"Planner failed: #{reason}"`. `LLM.Operation.normalize_error/1` returns arbitrary binaries unchanged. A provider payload or secret included in a binary reason can reach ProjectConversations and PubSub.

Required behavior:

- Treat unexpected binary planner errors as generic user-facing failures.
- Preserve sanitized detail only in logs.
- Add a regression where the planner returns a binary containing an API-key-shaped secret and assert persisted errors and broadcasts do not include it.

### P2 - Cancellation Is Not Concurrently Idempotent

References:

- `apps/blackboex/lib/blackboex/conversations.ex:108`
- `apps/blackboex/lib/blackboex/page_conversations.ex:166`
- `apps/blackboex/lib/blackboex/flow_conversations.ex:180`
- `apps/blackboex/lib/blackboex/playground_conversations.ex:183`
- `apps/blackboex/lib/blackboex/project_conversations.ex:170`

`cancel_run/1` checks terminal status on the caller's struct before the transaction. Two concurrent callers holding the same stale running struct can both update the row and append duplicate cancellation events.

Required behavior:

- Lock and reload the run inside the cancellation transaction before deciding whether to transition.
- Append exactly one cancellation event per run transition.
- Add concurrent cancel tests for all five conversation contexts.

### P2 - API Chat Late File Events Are Not Run-Scoped

Reference:

- `apps/blackboex_web/lib/blackboex_web/live/api_live/edit/chat_live.ex:426`

`ChatLive` guards terminal and many step events by active `run_id`, but `manifest_ready`, `file_started`, and `file_completed` payloads do not carry a run id and are applied unconditionally. If such messages are already in the LiveView mailbox after cancel/unsubscribe, the UI can show stale virtual files or status for a canceled run.

Required behavior:

- Include `run_id` in manifest and file streaming broadcasts.
- Guard these handlers with the active run check.
- Add LiveView regressions for late manifest/file events after cancel.

### P2 - BroadcastAdapter Page Topic Still Reads Organization From Task Params

Reference:

- `apps/blackboex/lib/blackboex/project_agent/broadcast_adapter.ex:96`

Phase 04 hardened dispatch so task params cannot override project scope, but `BroadcastAdapter.topic_for/1` still reads page `organization_id` from `task.params`. Current production advancement is poll/re-entry driven, so this is not the highest-risk path, but it preserves a scope footgun for future listener activation.

Required behavior:

- Use the owning `Plan.organization_id` when building page topics.
- Prefer `topic_for(task, plan)` for scoped topic building.
- Add a regression proving task params cannot alter the subscribed page topic.

## TDD Plan

Implement Phase 07 in small increments. Every code change must start with a failing focused regression.

1. API edit accept runtime contract.
   - Failing tests: accept on a registered published API updates the live route; compile failure leaves files/proposal unchanged.
   - Then implement compile/register/schema extraction as part of accept.
2. Edit run live-state immutability.
   - Failing test: edit run start leaves existing validation report unchanged.
   - Then gate validation reset by run type.
3. Public facade boundary hardening.
   - Failing tests: Project/Page/Flow/Playground reject malformed or missing-user inputs without enqueueing jobs.
   - Then normalize facade contracts.
4. LLM caller attribution.
   - Failing test: collaborator-started API agent usage is charged to collaborator.
   - Then thread run user id into API LLM metadata.
5. Event/cancel durability.
   - Failing tests: API duplicate event sequence rejected; concurrent cancel creates one event.
   - Then add database constraint and lock/reload terminal checks.
6. Error and UI leakage.
   - Failing tests: binary planner errors are generic; late unscoped file events are ignored.
   - Then normalize errors and add run ids to streaming UI events.

## Verification Gate

Phase 07 is not complete until all of these pass:

- Focused tests for every gap above fail before implementation and pass after implementation.
- `rtk mix test apps/blackboex/test/blackboex/samples/english_only_test.exs`
- `rtk make test`
- `rtk make lint`
- Manual or automated smoke check: publish/register an API, invoke it, accept an AI edit, invoke it again, and verify the endpoint returns the edited behavior without restart.

## Acceptance Criteria

- Accepting an API edit either atomically promotes compiled live behavior or leaves the system unchanged with a stable error.
- Rejecting or canceling an edit never mutates live API files, versions, validation metadata, registry modules, or endpoint behavior.
- All AI agent public facades have consistent scope, user, message, size, and busy semantics.
- LLM usage, cost, and rate limiting are attributed to the run initiator.
- Event sequencing and cancellation are protected by database and transaction contracts, not only by best-effort code paths.
- User-facing and PubSub error payloads do not contain raw provider payloads, inspected changesets, or secrets.
- Tests prove end-to-end runtime behavior, not only row-level writes.
