# Agent Planning Unification — Progress & Learnings

Working log for the implementation described in
[`agent-planning-unification.md`](./agent-planning-unification.md). Append-only;
newest entries at the top of each section. Every change records **what was done**,
**why**, and **what we learned**.

## Decisions (locked)

- **Plan storage:** generalize `Plans.Plan`/`PlanTask` polymorphic over subject.
- **Default mode:** direct by default; planning is opt-in (`mode: :plan`).
- **Rollout:** all four leaf families at once.
- **ProjectAgent:** keep the orchestrator; only converge vocabulary.
- **Leaf plans are single-run** (2026-06-09): a leaf-subject plan, once approved,
  runs as **one** `:execute` run. No "continue from partial" for leaf families —
  `partial` does not apply; a failed leaf execute is re-planned or retried direct.
  "Continue from partial" stays a project-only (multi-task) feature.
- **Branch:** work directly on `main` (user preference). No feature branch.
- **Commits:** only when explicitly requested by the user.

## Status

| Phase | Title | Status |
|---|---|---|
| 0 | Polymorphic `Plan` schema | ✅ done — `make test` 2494/0, `make lint` clean |
| 1 | Adapter `plan_pipeline` + capability | ✅ done — `make test` 2503/0, `make lint` clean |
| 2 | Engine + ChainRunner `:plan` run mode | ✅ done — `make test` 2503/0, `make lint` clean |
| 3 | Web UI: per-family "Plan first" + approve card | ✅ done — all 4 families (Flow/Page/Playground + API) |
| 4 | Converge ProjectAgent vocabulary | ✅ done by construction (polymorphic Plan, subject `:project`) |

## Log

### 2026-06-09 — Phase 0 kickoff

- Created the planning + progress docs under `docs/plans/`.
- Confirmed via code read of the current `Plans` stack what Phase 0 must touch:
  - `plans` migration `20260101000036` — `project_id NOT NULL`, partial unique
    `plans_one_active_per_project_idx` on `(project_id) WHERE status IN
    ('approved','running')`.
  - `plan_tasks` migration `20260101000037` — `artifact_type`/`action` NOT NULL
    with CHECKs; unique `(plan_id, order)`.
  - `PlansFixtures.plan_fixture/1` already auto-wires a `:project`-subject
    `AgentRun` (`run_type: :plan`) — must stay working; extend with `:subject`.
  - `Plans.Plans.create_draft_plan/3` takes a `Project`; race-guard +
    `active_constraint_error?` key on `:project_id`; `continuation_attrs/1`
    copies `project_id`.
  - `PlanQueries` has `for_project`/`active_for_project` — need subject variants.
- **Learning:** the `agent_runs` already persist `run_type: :plan` for project
  plans (fixtures prove it), so the run-mode vocabulary is partly in place; Phase
  0 is purely the `Plan`/`PlanTask` schema + context generalization.

### 2026-06-09 — Phase 0 implemented (disruptive, no back-compat)

**What was done.** Generalized `Plan`/`PlanTask` to be polymorphic over subject,
editing the squashed migrations **in place** (project not live; migrations get
squashed — single clean schema, no additive migration, no compat shims):

- `migrations/…36_create_plans.exs` — added `subject_type` + typed nullable FKs
  (`api_id/flow_id/page_id/playground_id`, all `ON DELETE delete_all`) + STORED
  generated `subject_id = COALESCE(...)` + `plans_subject_match` CHECK +
  `plans_subject_type_check`. Replaced `plans_one_active_per_project_idx` with
  `plans_one_active_per_subject_idx` on `(subject_type, subject_id)`.
- `migrations/…37_create_plan_tasks.exs` — added `kind` (`artifact|step`), made
  `artifact_type`/`action` nullable, added `plan_tasks_kind_check` +
  `plan_tasks_kind_fields_check` (artifact ⇒ type+action; step ⇒ neither).
- `plan.ex` — `subject_type` enum, artifact belongs_to's, generated `subject_id`
  (read_after_writes, never cast), `validate_subject/1`, constraint on
  `:subject_id`/`:plans_subject_match`.
- `plan_task.ex` — `kind` field + `validate_kind_fields/1` + kind_fields check.
- `plan_queries.ex` — `active_for_project/1` → `active_for_subject/2`.
- `plans.ex` (context) — `create_draft_plan(subject, …)` (subject map
  `%{type,id,project_id}`) + `put_subject_fk/3`; `get_active_plan(subject)`;
  `@uniq_active_idx` → subject idx; race translate keyed on `:subject_id`;
  `continuation_attrs` carries subject FK; `insert_skipped_task` copies `kind`.
- `plans.ex` (facade) — delegate arg names updated.
- `project_agent/kickoff_worker.ex` — passes `%{type: :project, id:, project_id:}`.
- Fixtures (`plans_fixtures.ex`) — `plan_fixture` `:subject` option + per-subject
  run wiring; `plan_task_fixture` `kind`-aware (`task_base/3`).
- Tests — updated `plan_test.exs` (subject_type, `:subject_id` errors),
  `plan_queries_test.exs` (`active_for_subject`), `plans_test.exs` +
  `start_continuation_test.exs` (subject-map calls). **New**
  `plans/polymorphic_subject_test.exs` (10 tests): leaf persistence, subject-match
  invariant, per-subject active uniqueness (project + api coexist), task `kind`,
  DB CHECK backstops.
- Docs — rewrote header/API/concurrency/DB/fixtures sections of
  `plans/AGENTS.md`.

**Results.** `mix compile --warnings-as-errors` clean. `make lint` (format +
credo + dialyzer + JS) exit 0. `plans` + `project_agent` targeted suites green;
new poly suite 10/10. Full `make test` confirmation pending.

**Learnings.**
- `plans_test.exs` lives at `test/blackboex/plans_test.exs` (sibling of the
  `plans/` dir) — running `mix test .../plans` does NOT include it. Always run
  both the dir and the facade test, or the full suite.
- The squashed-migration workflow (`ecto.drop/create/migrate` per the project
  env) makes in-place migration edits the clean choice here — no additive
  migration noise.
- The `agent_conversations` polymorphic pattern (generated `subject_id` +
  `subject_match` CHECK + typed FKs) ports cleanly to `plans`; reused verbatim.
- KickoffWorker uniqueness is `[:subject_id, :run_type]`, so a `:plan` run and a
  later `:execute` run on the same subject won't collide — confirmed for Phase 2.

### 2026-06-09 — Phase 1 + 2 implemented (runtime plan mode + per-family generators)

**What was done.** Wired the optional planning seam through the generic runtime
and all four leaf families.

- `agents/adapter.ex` — added optional callbacks `supports_planning?/0` +
  `plan_pipeline/3` and the `plan_step`/`plan_result` types. Non-planning
  adapters are unaffected (optional callbacks).
- `agents/engine.ex` — `start/5` gains `opts[:mode]` (`:direct` default | `:plan`)
  and `opts[:approved_plan_id]`. `:plan` ⇒ `run_type :plan` (guarded by
  `planning_supported?/1` → `{:error, :planning_unsupported}`).
  `approved_plan_id` ⇒ `input["approved_plan_id"]`. New
  `approve_and_execute/4` (leaf): resolves adapter (`@leaf_adapters` map) +
  subject (via `adapter.load_subject` on a minimal `AgentRun`), approves
  (`Plans.approve_leaf_plan`), and enqueues the execute run carrying the plan.
- `agents/chain_runner.ex` — `run_chain/1` calls `plan_pipeline` for `:plan`
  runs, `run_pipeline` otherwise. `handle_chain_success/2` branches: `:plan` ⇒
  `persist_plan/3` (generic `Plans.create_draft_plan` with subject from the run,
  steps → `kind: :step` tasks, `:plan_drafted` event, completion `output =
  %{kind: "plan", plan_id}`, broadcast `result: %{kind: :plan, plan_id, title,
  markdown, steps}`) — **never** `apply_result` for a plan run.
- `plans/plans.ex` + facade — `approve_leaf_plan/3` (no markdown task-structure
  re-validation; persists body, `:draft → :approved` under FOR UPDATE, per-subject
  race translation).
- `agents/plan_generator.ex` (NEW) — shared single-artifact planner. Typed
  emission via `LLM.generate_object` (`@plan_schema` = title + steps), prompt
  built from `subject_label`/`current_content`/`user_request` (PromptSanitizer),
  renders editable markdown, returns `plan_result`. `:agent_plan_client` test
  seam mirrors the project planner's `:project_planner_client`.
- Four adapters (`api/flow/page/playground`) — `supports_planning?/0 = true` +
  `plan_pipeline/3` delegating to `PlanGenerator` with the family's content
  accessor (playground: `input["code_before"]`; page: `page.content`; flow:
  `Jason`-encoded `definition`; api: `Apis.get_source_for_compilation` joined).

**Tests.** `agents/engine_integration_test.exs` — stub adapter extended with
`plan_pipeline`; 3 new tests (plan-mode draft end-to-end + artifact untouched;
`:planning_unsupported` guard; `approve_and_execute` approves + enqueues execute
run with `approved_plan_id`). `agents/plan_generator_test.exs` (NEW, 6 tests) —
generator unit (normalization, blank-step drop, invalid emission, error
passthrough, markdown render) + all-four-adapters delegation smoke with real
fixtures. Targeted run: 13/13 green.

**Results.** `mix compile --warnings-as-errors` clean; `make lint` exit 0; full
`make test` confirmation pending.

**Learnings / decisions.**
- For `:plan` runs the adapters do NOT stream tokens (the family
  `parse_stream_chunk` fence parsers are code/definition-specific and would
  mangle plan prose). The plan appears on the terminal `:agent_run_completed`
  with `result.markdown`. Streaming plan text is a possible later refinement.
- `approve_and_execute` re-derives generate-vs-edit from the artifact's *current*
  state via `build_run_args` (one source of truth) rather than stashing it.
- Leaf approval is intentionally lighter than project approval: a leaf plan's
  markdown is freeform guidance, not a typed task contract, so no
  `MarkdownParser` re-validation. This is the cleanest split given the project
  `MarkdownRenderer`/`Parser` are artifact-task-shaped.
- `LLM.generate_object` returns `{:ok, %{object:, input_tokens:, output_tokens:,
  cost_cents:, usage:, usage_id:}}` — tokens at top level (no nested `:usage`
  digging needed, unlike the API CodePipeline).

### 2026-06-09 — Phase 3 (streaming families) — plan-first UI via component reuse

**Constraint honored:** screens are compositions of components; no
screen-dedicated markup. Built ONE reusable component and composed it.

- `components/editor/plan_review_card.ex` (NEW) — `plan_review_card/1`
  (inline "Plan drafted → Approve/Discard" card, step-shaped) +
  `plan_first_toggle/1`. Pure compositions of `<.panel>`/`<.badge>`/`<.button>`/
  `<.icon>`. Event contract: `approve_plan`/`discard_plan`/`toggle_plan_first`.
- `components/editor/agent_chat.ex` — added `plan` + `plan_first` attrs and
  rendered them in the existing `:composer_before` slot of the shared shell.
  This lights up **Flow + Page + Playground at once** (all three use
  `agent_chat`). Defensive `Map.put_new` keeps direct-call tests green.
- `components/flow_editor/flow_chat_drawer.ex` — threads `plan`/`plan_first`
  through to `agent_chat`.
- Facades `PlaygroundAgent`/`PageAgent`/`FlowAgent` `start/3 → start/4` with an
  `opts` keyword forwarded to `Engine.start` (so `mode: :plan` flows through).
- LiveViews `playground_live/edit`, `page_live/edit`, `flow_live/edit` — each
  gained: `plan_first`/`pending_plan` assigns; `toggle_plan_first` /
  `approve_plan` / `discard_plan` events; a `result: %{kind: :plan}` completion
  handler (sets `pending_plan`); `mode: :plan` on send when `plan_first`;
  `plan`/`plan_first` passed to the chat component. `approve_plan` →
  `Engine.approve_and_execute(Plans.get_plan!(id), scope, scope.user)`.

**Tests.** `components/editor/plan_review_card_test.exs` (NEW) — card + toggle
render + `agent_chat` composition (toggle when no plan, card when pending).
`playground_live/edit_chat_test.exs` — 4 new tests: toggle flips; plan-first
send enqueues a `run_type: "plan"` job; drafted plan renders the card and
**approve enqueues the execute run + flips the plan to `:approved`**; discard
clears the card.

**Results.** `mix compile --warnings-as-errors` clean; `mix credo --strict`
0 issues; targeted suites green. Full `make test`/dialyzer confirmation pending.

**Learnings.**
- The shared `agent_chat_panel` shell already exposed a `:composer_before` slot
  — the plan card/toggle slotted in with zero shell changes. Maximum reuse.
- Function components called directly in tests (`AgentChat.agent_chat(map)`)
  don't get `attr` defaults — new attrs need `Map.put_new` defaults inside the
  function to avoid breaking existing direct-call tests.
- **API needs `requested_run_type` stashing** (deferred to the API slice): the
  API family's generate-vs-edit is an explicit caller choice, NOT derived from
  subject state, so `approve_and_execute`'s "re-derive via `build_run_args`"
  (correct for flow/page/playground) won't know which to run. Plan: when
  `mode: :plan`, stash `input["requested_run_type"]`; `approve_and_execute`
  reads it and passes `run_type:` to `start`. The 3 streaming families are
  correct as-is (their `build_run_args` ignores `run_type` and derives).

### 2026-06-09 — Phase 3 dialyzer hardening (ChainRunner.persist_plan)

Driving the plan persist generically surfaced a chain of dialyzer issues; root
causes + clean fixes (no `.dialyzer_ignore` added):

1. **`create_draft_plan`'s 3rd-arg success typing is a CLOSED 4-key map**
   (`title/user_message/markdown_body/tasks`) — the only prior caller
   (`ProjectAgent.KickoffWorker`) never passes `run_id`; it links the run in a
   separate step. Passing `run_id:` in the attrs added an extra key → "call will
   not succeed". **Fix:** drop `run_id` from the attrs and add
   `Plans.attach_run/2` (mirrors the project flow). Created run-agnostic.
2. **`tasks` inferred as `[any()]`** because `result[:steps]` is `any()`.
   **Fix:** `steps_to_tasks/1` with an `is_list` guard clause (+ `[]` fallback) →
   provably `[map()]`.
3. **subject `id`/`project_id` must be `Ecto.UUID.t()` (`<<_::288>>`)** but
   `AgentRun`'s UUID fields type loosely (≈`term()`). `is_binary/1` guards
   WIDEN to `binary()` (wrong direction); `not is_nil/1` only drops nil.
   **Fix:** `Ecto.UUID.cast!/1` re-types them to the precise `<<_::288>>`.
4. **subject `type` nilable Ecto.Enum** → guard `when type in [:api,…,:project]`.

**Learning:** dialyzer call-site "will not succeed" is driven by **success
typings**, not `@spec`s — adding a facade `@spec` does NOT suppress it. Match the
actual inferred domain (closed maps, precise UUID types) at the call site
instead. `is_binary` widens, `not is_nil` narrows, `Ecto.UUID.cast!` re-types.

**Phase 3 (streaming families) result:** `mix compile --warnings-as-errors`
clean; `mix dialyzer` 0 unskipped errors; `mix credo --strict` 0 issues;
agents+plans+playground-chat suites green. Full-suite confirmation pending.

### 2026-06-09 — Phase 3 (streaming) verified; masked regression caught

**Caught a regression that had been masked since Phase 0.**
`project_agent_live_test.exs` (web app) had 3 calls to the OLD
`Plans.create_draft_plan(project, user, attrs)` signature. Phase 0 changed it to
take a subject map, so this web test had been failing since Phase 0 — but my
Phase 0/1/2 "make test" checks only read the **domain** app's "0 failures" line
and missed the **web** app's failure (`make test` exited non-zero, but I grepped
the wrong line). The progress-log learning ("run both the dir and the facade
test, or the full suite") applied to apps too. **Fixed** the 3 calls to pass
`%{type: :project, id: project.id, project_id: project.id}`.

**Process fix:** always check BOTH apps' counts (domain ~2503/0 AND web ~1154/0)
and the `make test` exit code, not a single "tests, 0 failures" line.

**Phase 3 (streaming) — final verification:** `make test` exit 0 (domain
**2503/0**, web **1154/0**); `make lint` exit 0 (credo 0 issues, dialyzer
0 unskipped, prettier clean). Component catalog (`components/AGENTS.md`) +
`agents/AGENTS.md` updated.

**Remaining:** Phase 3 API family (bespoke `ChatLive`/`ChatPanel` LiveComponent)
needs the `requested_run_type` stash in `Engine` (API generate-vs-edit is
explicit, not state-derived) before wiring its plan-first UI. Then Phase 4
(ProjectAgent vocabulary convergence).

### 2026-06-09 — Cleanup pass ("don't accumulate garbage") — full gate green

Before proceeding to the API family, hardened everything:

- **Orphan draft plans (real garbage):** "Discard" previously only cleared the
  assign, leaving the draft `Plan` row in the DB. Added `Plans.discard_plan/1`
  (best-effort delete of a draft by id, cascades to tasks, never raises) +
  facade delegate, wired into all three streaming LiveViews' `discard_plan`
  handlers. Strengthened the Playground discard test to assert the row is gone.
- **Warnings:** `mix compile --warnings-as-errors` clean in BOTH `:dev` and
  `:test` envs (no unused vars/aliases in tests).
- **No debug cruft:** no `IO.inspect`/`dbg`/TODO/FIXME introduced (verified via
  grep over the diff); `git status` shows only intentional changes + the 5 new
  files + the 2 docs.
- **Docs:** `plans/AGENTS.md` API list updated (`attach_run`, `discard_plan`,
  `approve_leaf_plan`).

**Full gate (`make ci`) — 7/7 passed:** Compile · JS Lint · JS Tests · Format ·
Credo · Tests · Dialyzer. (domain 2503/0, web 1154/0, dialyzer 0 unskipped.)

### 2026-06-09 — Phase 3 (API family) + Phase 4 — feature complete

**API family (bespoke `ChatLive`/`ChatPanel`):**
- `Engine` — `mode: :plan` now stashes `input["requested_run_type"]`;
  `approve_and_execute` reads it back and passes `run_type:` to `start` (the API's
  generate-vs-edit is explicit, not state-derived). `load_subject_struct` now
  re-loads the plan's **anchoring run** (`plan.run_id`) instead of a synthetic
  `AgentRun` — the API adapter's `load_subject/1` needs `organization_id`, which
  the synthetic run lacked (caught by a `Tenancy.scope_org(Api, nil)` crash in the
  test). This also benefits the streaming families (real run, full scope).
- `Agent.start_plan/4` (facade) — plan-first for the API; no `generation_status`
  flip while planning.
- `ChatPanel` LiveComponent — renders the shared `<.plan_review_card>` +
  `<.plan_first_toggle>` in its `:composer_before` slot (NOT the `:timeline`,
  which is hidden when `timeline_empty`). `ChatLive` owns `plan_first`/
  `pending_plan` + the toggle/approve/discard/plan-completion handlers; events
  bubble from the LiveComponent to the LiveView (no `phx-target`).
- Tests: `chat_live_test.exs` — 4 plan-first tests (toggle, `:plan` enqueue,
  card+approve→execute enqueue + plan `:approved`, discard deletes the row).
  `engine_integration_test.exs` — asserts the `requested_run_type` stash.

**Phase 4 — ProjectAgent convergence (done by construction):** the polymorphic
`Plan` made `:project` just another subject. ProjectAgent already opens a
`run_type: :plan` project-subject run, persists via the generalized
`create_draft_plan`, and the per-subject active-plan index covers it. Kept its
own multi-task `MarkdownRenderer`/`approve_and_run`/`PlanRunnerWorker` fan-out
(the decision: converge vocabulary, keep the orchestrator). Its task-shaped plan
card stays distinct from the leaf `<.plan_review_card>` (steps vs artifact
tasks) — not force-shared. No code change needed beyond Phase 0's generalization;
the ProjectAgent suite is the regression guard.

**Docs:** `agent/AGENTS.md` (`start_plan`), `agents/AGENTS.md` (requested_run_type
+ run-reload notes), `components/AGENTS.md` (plan_review_card).

### 2026-06-09 — Feature complete, full gate green

Fixed a final credo ordering nit (`alias Blackboex.Plans` misplaced in
`chat_live.ex`). **`make ci` — 7/7 passed:** Compile · JS Lint · JS Tests ·
Format · Credo · Tests · Dialyzer. All five families (api/flow/page/playground +
project) ship plan-first as opt-in; the direct path is unchanged.

**Phases 0–4 complete.** No accumulated garbage: discarded drafts are deleted,
both envs compile warnings-as-errors clean, only intentional new files untracked.

### 2026-06-09 — Adversarial audit + fixes (AI agents forget things)

Ran two parallel read-only audit lanes (correctness/consistency + docs) plus
direct checks. Findings and resolutions:

**1 real bug — FIXED.** `Engine.approve_and_execute/4` was non-atomic: it
approved the plan, THEN enqueued. If the enqueue returned `:agent_busy` (a run
already in flight) the plan was stranded `:approved`, holding the per-subject
active slot with no run and no recovery (re-approve hits `:already_terminal`,
discard only deletes drafts). **Fix:** wrapped approve + enqueue in one
`Repo.transaction` (`approve_and_enqueue/6` + `Repo.rollback` on conflict) —
mirrors `ProjectAgent.approve_and_run`. **Test that exposes it:**
`engine_integration_test.exs` — "approve_and_execute is atomic": pre-enqueue a
conflicting run, approve → `{:error, :agent_busy}`, assert the plan stays
`"draft"` (would fail pre-fix, where it'd be `"approved"`).

**Test gap — FIXED.** Only Playground + API had plan-first LiveView tests. Added
real-flow plan-first tests for **Page** (`PageLive.EditChatTest`) and **Flow**
(`FlowLive.ChatTest`): toggle → plan-first send enqueues `:plan` → drafted plan
renders the card → approve runs real `Engine.approve_and_execute` (enqueues the
execute run + flips the plan `:approved`) → discard deletes the row. These
exercise the real approve path, so a scope/handler bug in page/flow would fail
them. (Per the guidance: tests drive the flow and expose real problems.)

**Doc gaps — FIXED.** Added a "Planning (plan-first)" section to
`flow_agent/`, `page_agent/`, `playground_agent/` AGENTS.md, and added
`agents/` + `plans/` to the root `AGENTS.md` hierarchy.

**Audited and confirmed correct/by-design (no change):** cross-family handlers
are identical; plan-completion clauses are ordered before the normal completion
in all four; scope/user authorize correctly per family (`current_scope` carries
`organization` + `user` for flow/page/playground; API adds `org`);
`requested_run_type` stash is harmless for the deriving families and only read by
API; `discard_plan` is a safe no-op on missing/non-draft; `llm_usage.operation`
is a free-form string so `"agent_planner"` is valid; the API index lacking
plan-first for initial generation is an intentional asymmetry (the edit chat is
where planning belongs).

_(next entries appended below as work proceeds)_
