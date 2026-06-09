# Agent Planning Unification — Implementation Plan

> Goal: every agent family (api, flow, page, playground — and project) can
> **optionally produce a reviewable plan before implementing**. Planning is
> **opt-in** ("Plan first" toggle); the current direct-execute path stays the
> default. Built on the already-unified `Blackboex.Agents` runtime.

## Locked decisions (2026-06-09)

1. **Plan storage:** generalize `Plans.Plan` / `Plans.PlanTask` to be
   **polymorphic over subject** (api/flow/page/playground/project), mirroring
   `agent_conversations`. One `Plan` schema serves both the existing
   multi-artifact project plan and the new single-artifact plan.
2. **Default mode:** **direct by default, planning opt-in.** A `mode:` /
   `plan_first:` flag drives the plan phase; absent ⇒ today's behavior.
3. **Rollout:** **all four leaf families at once** (shared Adapter/Engine seam),
   then converge the project orchestrator onto the same vocabulary.
4. **ProjectAgent:** **keep the orchestrator** (`Plans.Plan` + the three
   `:project_orchestration` workers). It becomes "the `:project` subject of the
   same polymorphic Plan + the same `run_type :plan/:execute` vocabulary." No
   rewrite of the stable fan-out machinery.

## The core idea

The runtime already has the seam: `Adapter` + `run_type`. The DB already allows
`run_type ∈ {…, plan, execute}` and `agent_events ∈ {plan_drafted,
plan_approved, task_dispatched, …}`. The KickoffWorker uniqueness key is
`[:subject_id, :run_type]`, so a `:plan` run and a later `:execute` run on the
same subject don't collide.

**Plan is the single review/approve artifact for any subject. Execution
diverges by subject kind:**

| Subject | Plan content | On approval |
|---|---|---|
| `:project` (existing) | N tasks, each a separate artifact (artifact_type/action) | `PlanRunnerWorker` fans out one child `:execute` run per task (unchanged) |
| `:api` / `:flow` / `:page` / `:playground` (new) | the ordered **steps/changes** to that one artifact (markdown + optional checklist tasks) | **one** `:execute` run of that artifact's own pipeline, with the approved plan injected as guidance |

So the unification is: **adapter PRODUCES plan content; the runtime PERSISTS it
generically as a polymorphic `Plan`; approval triggers the subject-appropriate
executor.** Leaf families never gain task-fan-out; they get a single
plan-guided execute run.

## Lifecycle (unchanged states, generalized subject)

```
draft → approved → running → done | partial | failed     (project)
draft → approved → running → done | failed               (leaf: single execute run, no "partial")
```

`draft` plans are mutable (the user edits the markdown before approving), exactly
like the project flow today (`MarkdownParser.parse_and_validate/2`).

---

## Phase 0 — Polymorphic `Plan` schema (foundation)

**Files:**
- `apps/blackboex/priv/repo/migrations/<ts>_generalize_plans_subject.exs` (new)
- `apps/blackboex/lib/blackboex/plans/plan.ex`
- `apps/blackboex/lib/blackboex/plans/plan_task.ex`
- `apps/blackboex/lib/blackboex/plans/plan_queries.ex`
- `apps/blackboex/lib/blackboex/plans/plans.ex`
- `apps/blackboex/lib/blackboex/plans.ex` (facade)

**Migration (forward-only, additive):**
- Add `subject_type :string` to `plans` (CHECK
  `IN ('api','flow','page','playground','project')`), default `'project'`
  backfill so existing rows are valid.
- Add nullable typed FKs `api_id`/`flow_id`/`page_id`/`playground_id`
  (`references(..., on_delete: :delete_all)`). `project_id` **stays NOT NULL**
  (every artifact resolves to a project; preserves the existing composite
  org/project invariant and cascade).
- Add `subject_id :binary_id` as a **generated stored column** =
  `COALESCE(api_id, flow_id, page_id, playground_id, project_id)` (same pattern
  as `agent_conversations`); expose as
  `field :subject_id, Ecto.UUID, read_after_writes: true` — never cast.
- Add `agent_plans_subject_match` CHECK: exactly one artifact FK set and
  coherent with `subject_type` (project rows have all four artifact FKs null).
- **Replace** `plans_one_active_per_project_idx` with
  `plans_one_active_per_subject_idx` =
  `unique_index(:plans, [:subject_type, :subject_id], where: "status IN ('approved','running')")`.
  (Per-subject "one active plan" — a project plan and an API plan don't block
  each other.)

**`Plan` schema changes:**
- Add `field :subject_type, Ecto.Enum, values: [:api, :flow, :page, :playground, :project]`.
- Add `belongs_to :api/:flow/:page/:playground` + keep `belongs_to :project`.
- Add `field :subject_id, Ecto.UUID, read_after_writes: true`.
- `changeset/2`: cast the new subject FK + `subject_type`; require exactly one
  consistent with subject_type; **rename** the `unique_constraint` name to
  `:plans_one_active_per_subject_idx`. Keep `project_id` required.

**`PlanTask` changes:**
- Leaf-subject plans use tasks as **intra-artifact steps**, not separate
  artifacts. Make `artifact_type`/`action`/`target_artifact_id` **optional** and
  add a task `kind :string` CHECK `IN ('artifact','step')` (default `'artifact'`).
  - `kind: :artifact` → the existing project dispatch semantics (requires
    artifact_type/action). Validated as today.
  - `kind: :step` → a checklist step inside a leaf plan (title +
    acceptance_criteria only; never dispatched).
- The `:skipped` creation-time rule stays.

**`Plans` context (`plans.ex`):**
- `create_draft_plan/3` currently hard-codes `project_id:` from a `Project`.
  Generalize to `create_draft_plan(subject, user, attrs)` where `subject` is the
  artifact or project struct; resolve `subject_type` + the right FK +
  `project_id`. Keep a `Project`-arg clause for the ProjectAgent caller
  (back-compat) or update its one call site.
- `get_active_plan/1`, `active_for_project` query, the
  `@uniq_active_idx`/`active_constraint_error?` keyed on `:project_id`, and
  `continuation_attrs/1` all need a subject-aware variant. Add
  `get_active_plan_for_subject/1` and `active_for_subject/1` in `PlanQueries`.
  `translate_active_constraint` keys on `:subject_id` instead of `:project_id`.
- `start_continuation/2` continuation_attrs must carry subject FKs.

**Tests (TDD — write first):**
- `Blackboex.Plans.MigrationTest` (raw-SQL characterization): generated
  `subject_id`, subject_match CHECK, per-subject partial unique active,
  task `kind` CHECK. (mirror `AgentConversations.MigrationTest`.)
- `Blackboex.Plans.SchemasTest`: changeset casting per subject_type, `subject_id`
  never cast, leaf vs artifact task `kind` validation.
- Extend `Blackboex.PlansTest` (context): `create_draft_plan` for each leaf
  subject; per-subject active-plan uniqueness; continuation carries subject.
- Update `PlansFixtures` (`plan_fixture/1`, `plan_task_fixture/1`,
  `approved_plan_fixture/1`, `partial_plan_fixture/1`) to accept a `:subject`
  (default project, preserving current callers) — **fixture-first policy**.

**Docs:** new `apps/blackboex/lib/blackboex/plans/AGENTS.md` (or update if exists)
documenting the polymorphic subject; update CLAUDE.md fixture table if signatures
change.

---

## Phase 1 — Adapter behaviour: `plan_pipeline` + capability

**Files:**
- `apps/blackboex/lib/blackboex/agents/adapter.ex`
- the four adapters: `agents/adapters/{api,flow,page,playground}.ex`

**Behaviour additions (all optional callbacks, so non-planning subjects are
unaffected):**
```elixir
@callback supports_planning?() :: boolean()           # default false via Engine guard
@callback plan_pipeline(run(), token_sink(), opts()) :: {:ok, plan_result()} | {:error, term()}
# plan_result :: %{title: String.t(), markdown: String.t(), steps: [step], summary: String.t(),
#                   input_tokens:, output_tokens:, cost_cents:}
# step :: %{title: String.t(), acceptance_criteria: [String.t()]}
@optional_callbacks [..., supports_planning?: 0, plan_pipeline: 3]
```

**Per-family `plan_pipeline/3`:** one guarded LLM call (`LLM.Operation` /
`generate_object`) that, given the subject's current state + user message,
emits a **plan of changes** for that artifact (NOT the artifact itself). Reuse
each family's existing prompt scaffolding (`FixPrompts`/`Prompts`) but with a
planning system prompt + the `@plan_schema`-style typed emission already proven
in `ProjectAgent.Planner` (steps + acceptance_criteria). Stream tokens via the
`token_sink` as `kind: :plan`.

- API: plan = "files/endpoints I will add/change + acceptance criteria"
  (the internal `step_plan_files` manifest is a good seed, surfaced to the user).
- Flow: plan = "nodes/edges I will add/change".
- Page: plan = "sections I will write/edit".
- Playground: plan = "the snippet's structure/changes".

**Tests:** per-adapter `plan_pipeline` unit test with a `Mox`-stubbed
`LLM.ClientMock` / `:..._planner_client` seam (mirror the FlowAdapter stream
test + ProjectAgent.Planner test).

---

## Phase 2 — Engine + ChainRunner: the `:plan` run mode

**Files:**
- `apps/blackboex/lib/blackboex/agents/engine.ex`
- `apps/blackboex/lib/blackboex/agents/chain_runner.ex`
- `apps/blackboex/lib/blackboex/agents/kickoff_worker.ex` (likely no change —
  it already carries `run_type`)

**Engine:**
- `start/5` accepts `opts[:mode]` (`:plan | :direct`, default `:direct`).
  - `:direct` → unchanged (`adapter.build_run_args` ⇒ `:generation`/`:edit`).
  - `:plan` → guard `adapter.supports_planning?()`; set `run_type: :plan`,
    `input: %{requested_run_type: <generate|edit>}` (remember what to execute on
    approval). Enqueue as today.
- New: `approve_and_execute(plan, scope, opts)` — the leaf analogue of
  `ProjectAgent.approve_and_run`. In one transaction: `Plans.approve_plan` +
  enqueue a `KickoffWorker` `:execute` run on the **same subject**, with
  `input: %{approved_plan_id: plan.id}`. Map Oban conflict → `:agent_busy`.
  - Route by subject_type: `:project` → existing `PlanRunnerWorker` path
    (keep `ProjectAgent.approve_and_run`); leaf → this new path. Consider a
    single `Plans.approve/3` facade that dispatches.

**ChainRunner — branch on `run.run_type`:**
- `:plan` → after `plan_pipeline` succeeds, **persist a draft `Plan` generically**
  (via `Plans.create_draft_plan(subject_from_run, user, plan_attrs)` built from
  `plan_result` + `MarkdownRenderer.render/1`), append `:plan_drafted` event,
  broadcast `{:agent_run_completed, %{run_id, result: %{kind: :plan, plan_id, markdown, steps}}}`.
  **No `adapter.apply_result`** for plan runs (no artifact mutation).
- `:execute` (and existing `:generation`/`:edit`) → today's path:
  `run_pipeline` → `adapter.apply_result`. When `input.approved_plan_id` is set,
  load the plan markdown/steps and pass as `opts[:approved_plan]` into
  `run_pipeline` so the family pipeline implements against the approved plan.
  On success, mark the plan `running → done` (leaf) via `Plans`.
- `run_chain/1` chooses `plan_pipeline` vs `run_pipeline` by run_type.

**Tests:**
- `Blackboex.Agents.EngineIntegrationTest` — extend the stub adapter to support
  planning; assert: `mode: :plan` ⇒ plan run ⇒ draft Plan persisted +
  `:plan_drafted` + `kind: :plan` completion; `approve_and_execute` ⇒ execute
  run ⇒ `apply_result` invoked with `approved_plan` ⇒ plan `done`.
- ChainRunner unit: plan-run branch persists Plan, skips `apply_result`;
  cancelled plan run skips persistence (existing invariant).

---

## Phase 3 — Web UI: per-family "Plan first" + inline approve card

**Files (the four editor LiveViews):**
- `apps/blackboex_web/lib/blackboex_web/live/api_live/edit/chat_live.ex`
- `apps/blackboex_web/lib/blackboex_web/live/flow_live/edit.ex`
- `apps/blackboex_web/lib/blackboex_web/live/page_live/edit.ex`
- `apps/blackboex_web/lib/blackboex_web/live/playground_live/edit.ex`
- shared chat components:
  `components/editor/{agent_chat.ex, chat_panel.ex}`
- reuse plan-card rendering from
  `components/editor/project_agent_chat_panel.ex`

**Per LiveView:**
1. Add a **"Plan first" toggle** beside the chat input (assign `plan_first?`).
   When on, the send handler calls the facade with `mode: :plan`.
2. Handle the new `kind: :plan` completion: assign `pending_plan` (the drafted
   Plan: markdown_body + steps) and render an **inline plan card** with
   Approve / Edit (editable markdown) / Discard — extract a shared
   `<.plan_review_card>` component from the existing ProjectAgent plan card so
   all five families render identically.
3. Approve → `phx-click="approve_plan"` → facade `approve_and_execute` →
   the normal `:execute` run streams in via the **existing** `:agent_delta` /
   `:agent_run_completed` handlers (no new streaming code; the execute run looks
   like a normal generation/edit to the UI).
4. Discard → drop the draft plan (set status, no execute).

The `kind: :plan` variant slots beside each family's existing result kinds
(`:edit`/`:explain`/`:content`/`:code`). The API family already has the
draft→approve→apply muscle (`ApiEditProposal`); plan-first is the same UX one
step earlier.

**Facades** (`agent.ex`, `flow_agent.ex`, `page_agent.ex`, `playground_agent.ex`):
add an optional `opts`/`mode` param threaded to `Engine.start`. Keep arity-3
back-compat (default `:direct`).

**Tests:** LiveView tests per family — toggle on ⇒ plan card renders ⇒ approve ⇒
execute run completes ⇒ artifact applied; toggle off ⇒ unchanged direct path.

**Docs:** `components/AGENTS.md` (new `<.plan_review_card>`), `live/AGENTS.md`
(plan-first flow per family), each family's domain `AGENTS.md`.

---

## Phase 4 — Converge ProjectAgent vocabulary (no rewrite)

**Files:** `project_agent/*`, `project_agent_live/index.ex`.

- ProjectAgent keeps its workers and fan-out. Changes are alignment-only:
  - It already opens a `:project` run; ensure `run_type: :plan` (it is) and that
    its draft uses the **generalized** `Plans.create_draft_plan` (subject
    `:project`) — should be a no-op if Phase 0 keeps the `Project` clause.
  - Confirm `plans_one_active_per_subject_idx` still enforces one active project
    plan (subject_type project) — equivalent to today.
  - Optionally surface the shared `<.plan_review_card>` in the ProjectAgent chat
    so the five families share one component.

**Tests:** existing ProjectAgent integration/real-session tests must stay green
(they're the regression guard for the schema generalization).

---

## Cross-cutting

- **TDD mandatory** (CLAUDE.md): every phase writes failing tests first.
- **`make test` + `make lint`** after each phase; zero Credo [D] / Dialyzer
  warnings. Polymorphic FKs + generated columns are Dialyzer-sensitive — spec
  the new changeset clauses.
- **Security:** plan markdown/steps go through `LLM.PromptSanitizer` before
  prompt interpolation (reuse Planner's pattern); user-facing errors stay
  generic; ownership checks in each adapter's `authorize/3` already gate the
  subject — the plan run reuses them.
- **Fixtures-first:** extend `PlansFixtures` before tests; no inline inserts.
- **Living docs:** update every AGENTS.md touched + CLAUDE.md fixture/setup
  tables in the same change (definition of done).
- **No commit** until explicitly requested.

## Suggested order & checkpoints

1. Phase 0 (schema) — biggest risk; land + green full suite before anything else.
2. Phase 1 + 2 (adapter plan_pipeline + Engine/ChainRunner plan mode) behind the
   stub adapter; no UI yet. Green `EngineIntegrationTest`.
3. Phase 1 real `plan_pipeline` for all four families + unit tests.
4. Phase 3 UI, one family at a time even though backend is all-at-once (smaller
   PRs, but the shared `<.plan_review_card>` lands once).
5. Phase 4 convergence + full regression.

## Open questions to resolve during impl

- Do leaf plans need "continue from partial"? Leaf execute is a single run, so
  `:partial` likely doesn't apply — `failed` ⇒ re-plan or retry direct. Decide
  when wiring Phase 2.
- Should `plan_first?` be remembered per project/user (a setting) or per
  message only? Start per-message (assign); revisit if users want a default.
