# AI Agent Editing Hardening - Phase 04: ProjectAgent Dispatch and Recovery

## Goal

Make ProjectAgent plan execution idempotent and safe. A plan task should never point at a child run that will not exist, and an edit task should never target an artifact outside the current project.

## Problem

ProjectAgent dispatch pre-generates child run ids and assumes the inserted Oban job will create exactly that run.

Current verified references:

- `apps/blackboex/lib/blackboex/project_agent/plan_runner_worker.ex`
  - `dispatch_next/2` calls `enqueue_child/2` and then `Plans.mark_task_running/2`.
  - `enqueue_child/2` pre-generates `child_run_id`.
  - `do_enqueue/3` passes the pre-generated `"run_id"` into child workers.
  - `do_enqueue/3` uses `Oban.insert!` for API, Flow, Page, and Playground child jobs.
  - `resolve_artifact_id/5` returns a binary `target_artifact_id` as-is.
- Child workers have unique constraints by artifact:
  - API `Agent.KickoffWorker` has `unique: [keys: [:api_id, :run_type], period: 30]`.
  - FlowAgent `KickoffWorker` has `unique: [keys: [:flow_id], period: 30]`.
  - PageAgent `KickoffWorker` has `unique: [keys: [:page_id], period: 30]`.
  - PlaygroundAgent `KickoffWorker` has `unique: [keys: [:playground_id], period: 30]`.
- `apps/blackboex/lib/blackboex/project_agent/recovery_worker.ex`
  - if `child_run_id` cannot be resolved, it fails the task as `"child_run_not_found"`.
- `apps/blackboex/lib/blackboex/project_agent/planner.ex`
  - Project inventory prompt includes artifact ids from the current project.
  - The planner schema accepts `target_artifact_id` as a string.

Risks:

- Oban may return a conflict job whose args do not contain the new pre-generated run id.
- A task can be marked running with a child run id no worker will create.
- If marking the task running fails after job insertion, the child job can become orphaned.
- An edit task can carry a binary artifact id that was not validated against the plan's project.

## Proposed Solution

Make dispatch transactional and validate target artifacts before enqueue.

Dispatch rules:

- For edit tasks, validate `target_artifact_id` belongs to the current plan project and organization.
- For create tasks, create the artifact in the current project only.
- Insert the child Oban job and mark the task running in one transaction.
- Detect `job.conflict?` and return `:agent_busy` or schedule retry; do not mark the task running with a new child run id.
- Do not allow RecoveryWorker to be the first component that discovers a missing child run caused by dispatch.

Recommended design:

- Keep pre-generated child run ids only when the inserted job is guaranteed to be the newly inserted job.
- Use `Ecto.Multi` or an equivalent transaction:
  - lock or reload the plan task
  - validate it is still pending
  - resolve and authorize artifact id
  - insert the Oban job
  - inspect conflict status
  - mark task running with the run id only if the job is new
- If Oban conflict is intentional busy behavior:
  - leave task pending and re-enqueue PlanRunner with backoff, or
  - mark task failed with `agent_busy`, depending on product decision.
- Add explicit telemetry/logging for dispatch conflicts.

## TDD Plan

Write failing tests first.

### Dispatch Conflict Tests

Extend `apps/blackboex/test/blackboex/project_agent/plan_runner_worker_test.exs`.

- When child Oban insert returns a conflict, the task is not marked running.
- The task does not receive a child run id that no child worker will create.
- RecoveryWorker does not later fail that task as `child_run_not_found` for a dispatch conflict.
- The plan runner either retries or marks a stable `agent_busy` failure, according to the chosen behavior.

### Transaction Tests

- If marking the task running fails, the child Oban job insert is rolled back.
- If artifact resolution fails, no child job is inserted.
- If a task is no longer pending, dispatch is skipped.

### Artifact Scope Tests

- API edit task with an API id from another project is rejected.
- Flow edit task with a Flow id from another project is rejected.
- Page edit task with a Page id from another project is rejected.
- Playground edit task with a Playground id from another project is rejected.
- Create tasks still create artifacts inside the current plan project.

### Recovery Tests

Extend `apps/blackboex/test/blackboex/project_agent/recovery_worker_test.exs`.

- RecoveryWorker handles legitimate missing child rows defensively.
- RecoveryWorker does not mask dispatch bugs that should have been rejected earlier.
- Terminal child run status updates still flow through `BroadcastAdapter`.

### Planner Tests

- Planner output containing an unknown edit target id fails validation before dispatch.
- Planner output containing duplicate tasks continues to deduplicate as current planner code intends.

## Implementation Steps

1. Add artifact scope resolution helpers inside ProjectAgent dispatch, or delegate to existing context facades where available.
2. Replace bare binary `resolve_artifact_id/5` success with scoped lookup.
3. Wrap child job insertion and `Plans.mark_task_running/2` in one transaction.
4. Replace `Oban.insert!` rescue flow with explicit result handling.
5. Handle `%Oban.Job{conflict?: true}` as a first-class outcome.
6. Decide retry vs fail behavior for busy artifacts and encode it in tests.
7. Update RecoveryWorker tests to cover the new dispatch contract.
8. Update ProjectAgent docs if "halt on failure" or "continue after failure" behavior is clarified.

## Acceptance Criteria

- A ProjectAgent task never points to a child run id that cannot be created by its child worker.
- Edit task targets are scoped to the current project and organization.
- Oban conflicts do not look like successful dispatches.
- Task state and child job insertion are atomic.
- RecoveryWorker remains a recovery mechanism, not normal dispatch validation.
