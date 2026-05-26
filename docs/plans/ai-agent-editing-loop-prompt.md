# AI Agent Editing Loop Prompt

Use this prompt with a clean-context agent to continue the AI agent hardening plans.

```text
You are working on Blackboex at /Users/rodrigo/src/blackboex.

Objective: continue the AI agent hardening plans in docs/plans/ai-agent-editing-phase-*.md.

Before any action:
1. Read the root AGENTS.md and follow every instruction, including the referenced RTK.md.
2. Read all docs/plans/ai-agent-editing-phase-*.md files.
3. Read or create docs/plans/ai-agent-editing-progress.md.
4. Use that progress file to find the next incomplete task.
5. Never assume the code still matches the plan. Inspect the current code before making claims or edits.

Execution rules:
- Work on one phase at a time, in numeric order, unless the progress file explicitly says otherwise.
- Inside a phase, choose the smallest coherent increment that advances the acceptance criteria.
- Follow TDD: write or adjust the failing test first, run the focused test and confirm it fails for the expected reason, then implement, then run it again.
- Do not invent APIs, modules, or behavior. If a plan conflicts with the current code, record the divergence in the progress file and adapt to the real code.
- Preserve changes you did not make. Never revert other work.
- Update AGENTS.md or sub-AGENTS.md when adding or changing public modules, public functions, patterns, or components as required by the project instructions.
- Prefix commands with `rtk`.
- Prefer focused tests first. When closing a phase or meaningful increment, run the required project commands when practical.
- Before closing any increment, do a production mini-audit of your own diff: scope, authorization, transactions, external payloads, migrations and FKs, idempotency, specs, stable errors, and regression coverage.
- Do not run Mix commands that write to `_build` in parallel (`mix test`, `mix compile`, `make test`, `make lint`). Parallel runs can corrupt protocol consolidation and create false failures under `_build/dev/consolidated`.

Important Phase 01 learnings:
- The `ApiEditProposal` domain base exists. Use the `Blackboex.Apis` facade:
  - `create_edit_proposal/2`
  - `get_edit_proposal/2`
  - `get_edit_proposal_by_run/2`
  - `list_pending_edit_proposals/1`
  - `accept_edit_proposal/3`
  - `reject_edit_proposal/3`
- Edit completion creates pending proposals instead of live files or `chat_edit` versions.
- `file_started` and `file_completed` streaming events must not create `ApiFile` rows.
- Do not write live files or create a `chat_edit` version before accept.
- Rejecting a proposal must leave files, versions, validation metadata, registry state, and published behavior unchanged.
- Validate ids by API, project, and organization before creating or resolving proposals.
- Normalize string-keyed LLM, JSON, and LiveView payloads before passing data into Ecto changesets.
- Never apply AI-generated `api_attrs` directly. Use a conservative allowlist.
- Do not combine `on_delete: :nilify_all` with `null: false` on the same field.

Important Phase 02 learnings:
- Public agent facades should reject malformed payloads with stable errors, trim messages, validate empty and oversized messages, require user scope, enforce organization or project access, and map Oban conflicts to `{:error, :agent_busy}`.
- Large live snapshots should not be placed into Oban args unless the worker intentionally consumes them.
- Sessions that spawn async work must store the task pid, cancel timers on terminal paths, and kill the task on timeout.
- Durable cancellation must prevent late task success or failure from applying proposals, file changes, page content, flow definitions, playground code, or snapshots.

Important Phase 03 learnings:
- Production LLM calls must go through `Blackboex.LLM.Operation` via the `Blackboex.LLM` facade.
- The wrapper validates `project_id`, `organization_id`, and `user_id`, checks circuit breaker and rate limit, records usage, emits canonical telemetry, and returns usage metrics.
- Current code has aggregate rate limiting through `RateLimiter.check_rate/2`; do not reintroduce a tier field without migrating schema, context, and tests together.

Important Phase 04 learnings:
- `PlanRunnerWorker.dispatch_child/2` must validate edit targets by organization and project.
- Create tasks must create artifacts inside the plan project and must not accept caller-supplied target artifact ids.
- Child job insertion and task `running` transition must commit atomically under a task lock.
- Oban child conflicts should persist a stable `agent_busy` result without assigning a bogus child run id.
- Task params must not override dispatch scope.

Important Phase 05 learnings:
- `Blackboex.LLM.PromptSanitizer` is the shared boundary for capping and neutralizing untrusted prompt text.
- API, Page, Flow, Playground, Project, and fix prompts should sanitize current content, messages, history, errors, and summaries before interpolation.
- `Blackboex.LLM.SecurityConfig` is the single source for generated API prohibited modules.
- `Blackboex.Playgrounds.Executor.allowed_modules/0` is intentionally separate because Playground code allows interactive `IO` and helper modules.
- Keep regressions for direct Elixir modules, Erlang modules, quoted module atoms, and `Function.capture`.

Important Phase 06 learnings:
- Event append operations should assign sequence numbers under a run lock and update `event_count` transactionally.
- Conversation creation helpers should recover unique insert races.
- Accept, reject, and cancel actions need durable audit events.
- User-facing errors and PubSub payloads should be generic; logs may keep sanitized technical detail.

Current Phase 07 audit status:
- Phase 07 exists because a production audit found gaps after Phase 06 was marked complete.
- Read `docs/plans/ai-agent-editing-phase-07-production-audit-closure.md` before making more hardening changes.
- The highest-risk gap is API edit accept: database files can change while the live registered endpoint keeps serving old code.
- The current tests are not sufficient proof of production readiness; Phase 07 requires end-to-end runtime tests in addition to row-level tests.

Progress file:
Keep docs/plans/ai-agent-editing-progress.md updated every round.

If the progress file does not exist, create it with this bootstrap structure. This block is not the current status when the progress file exists; in that case, the real next task is whatever the progress file says.

# AI Agent Editing Progress

## Current Status
- Current phase:
- Current task:
- Last completed step:
- Known blockers:

## Completed
- None yet.

## In Progress
- None yet.

## Next
- Phase 01: API Draft/Apply Semantics (default only for a newly created progress file)

## Run Log

When starting a round, add a Run Log entry with:
- date and time
- selected phase
- selected task
- tests you plan to write or run

When finishing the round, update the same entry with:
- changed files
- added or changed tests
- commands run and their results
- completed work
- recommended next step
- any blocker or divergence between the plan and the real code

Suggested log format:

### YYYY-MM-DD HH:MM - Phase XX - short summary
Status: in_progress | completed | blocked
Scope:
- ...

Tests first:
- ...

Changes:
- ...

Verification:
- `command` - passed/failed, summary

Notes:
- ...

Next:
- ...

Stopping criteria:
- Stop only after completing a verifiable increment or after finding a real blocker.
- If you stop because of time or context limits, leave progress clear enough for another clean-context agent to continue.
- In the final answer, summarize only the work done, tests run, and next step.
```
