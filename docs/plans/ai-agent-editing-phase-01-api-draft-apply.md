# AI Agent Editing Hardening - Phase 01: API Draft/Apply Semantics

## Goal

Make API chat edits behave like real reviewable proposals. A user must be able to reject an AI edit without any API file, API version, compiled module, or published behavior being changed.

## Problem

The current API chat UI exposes a pending edit review flow, but the backend already persists the generated files and creates a version before the user accepts the edit.

Current verified references:

- `apps/blackboex/lib/blackboex/agent/session/chain_runner.ex`
  - `handle_chain_success/2` calls `save_api_and_version(state, run, result, status)` before broadcasting completion.
  - `update_api_from_result/3` calls `Apis.upsert_files(api, files_from_result(result), %{source: "generation"})`.
  - `maybe_create_version/5` creates an API version with source `"chat_edit"` for edit runs.
- `apps/blackboex/lib/blackboex/agent/session/event_translator.ex`
  - `translate_pipeline_event({:file_completed, ...}, ...)` calls `StreamManager.save_file_content_to_db/4`.
- `apps/blackboex/lib/blackboex/agent/session/stream_manager.ex`
  - `save_file_content_to_db/4` creates or updates `ApiFile` rows directly.
- `apps/blackboex_web/lib/blackboex_web/live/api_live/edit/chat_live.ex`
  - `handle_agent_code_completed/4` assigns `pending_edit`.
  - `"reject_edit"` only clears the LiveView assign.
  - `do_accept_edit/4` only updates LiveView assigns and does not perform the first durable write.

This creates a product integrity bug: the user sees a proposal workflow, but the system has already applied the change.

## Proposed Solution

Introduce a real API edit proposal layer and make live API files change only on explicit accept.

Proposed domain shape:

- Add a durable proposal record for API agent output. The exact schema name can be decided during implementation, but it should live under the `Apis` context, for example `Blackboex.Apis.ApiEditProposal`.
- Store:
  - `api_id`
  - `organization_id`
  - `project_id`
  - `run_id`
  - `created_by_id`
  - `status`: `pending`, `accepted`, `rejected`, `superseded`
  - proposed source/test/doc files as structured JSON
  - summary and validation metadata
- Add facade functions in `Blackboex.Apis`, with specs:
  - create proposal from a completed agent run
  - get proposal scoped by organization
  - accept proposal in a transaction
  - reject proposal in a transaction
- On accept:
  - verify proposal is pending and belongs to the current scope's organization.
  - upsert files.
  - update API metadata/documentation.
  - create `ApiVersion` with source `"chat_edit"`.
  - mark proposal accepted.
  - optionally register/extract schema after commit.
- On reject:
  - verify scope and pending status.
  - mark proposal rejected.
  - do not update files or versions.
- Remove direct file writes from streaming events. Streaming should update PubSub/UI only. Durable source-of-truth changes happen from proposal acceptance.

Generation runs can still auto-apply if product wants "create new API immediately", but edit runs must not. If generation also needs review, reuse the same proposal path.

## TDD Plan

Write these tests before implementation and confirm they fail for the current code.

### Domain Tests

- `apps/blackboex/test/blackboex/agent/session/chain_runner_test.exs`
  - For an edit run with existing API files, `handle_chain_success/2` creates a pending proposal.
  - The original `ApiFile` contents remain unchanged after chain success.
  - No `"chat_edit"` `ApiVersion` is created before accept.
- `apps/blackboex/test/blackboex/apis/api_edit_proposal_test.exs`
  - Accepting a pending proposal updates all proposed files atomically.
  - Accepting creates exactly one `ApiVersion` with source `"chat_edit"`.
  - Rejecting a pending proposal leaves files and versions unchanged.
  - Accepting/rejecting a proposal from another organization returns `:unauthorized` or `:forbidden`.
  - Accepting an already accepted/rejected proposal returns a terminal-state error.
- `apps/blackboex/test/blackboex/agent/session/event_translator_test.exs`
  - Translating `{:file_completed, ...}` does not create or update `ApiFile` rows.
  - Streaming still broadcasts file events to subscribers.

### Web Tests

- `apps/blackboex_web/test/blackboex_web/live/api_live/edit/chat_live_test.exs`
  - A completed edit displays a pending proposal.
  - Clicking reject marks the proposal rejected and does not change DB files.
  - Clicking accept persists files and clears the pending proposal.
  - Reloading the page after an unaccepted completed run still shows the pending proposal, because the state is durable.

### Regression Tests

- Existing API generation tests should still pass.
- Add one test proving an edit failure after partial streaming leaves the original files intact.

## Implementation Steps

1. Add the proposal schema, migration, changeset, fixture, and query module.
2. Add facade functions to `Blackboex.Apis`; keep external callers out of the sub-context.
3. Change `Agent.Session.ChainRunner` so edit completion creates a proposal instead of calling `Apis.upsert_files/3`.
4. Change `Agent.Session.EventTranslator` and `StreamManager` so streaming does not write live API files.
5. Update API LiveView accept/reject handlers to call domain facade functions.
6. Ensure schema registration runs after accept, not after proposal creation.
7. Update event metadata so conversations can link to the proposal id.
8. Update fixtures and AGENTS docs if new modules are added.

## Acceptance Criteria

- Rejecting an API AI edit leaves DB files, versions, and compiled behavior unchanged.
- Accepting an API AI edit applies the exact proposed files once.
- A failed or timed-out run cannot leave partial files in the API.
- The UI wording matches backend semantics.
- `make test.domain`, `make test.web`, then `make test` and `make lint` pass.
