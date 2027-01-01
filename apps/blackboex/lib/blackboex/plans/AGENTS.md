# Plans Context

Typed, reviewable plans produced by individual artifact agents before they
implement. Planning exists only for artifact scopes:

- `:api`
- `:flow`
- `:page`
- `:playground`

There is no project-level plan subject and no project-level agent/orchestrator.

## Modules

| Module | Role |
|--------|------|
| `Blackboex.Plans` | Public facade. External callers use only this module. |
| `Blackboex.Plans.Plans` | Sub-context for creation, approval, state transitions, and race translation. |
| `Blackboex.Plans.Plan` | Schema. Artifact subject (`subject_type` + one artifact FK + generated `subject_id`). Statuses: `"draft"`, `"approved"`, `"running"`, `"done"`, `"failed"`. |
| `Blackboex.Plans.PlanTask` | Schema. Ordered review step with `title` and `acceptance_criteria`. Not dispatched individually. |

## Public API

```elixir
@spec list_plans_for_project(Ecto.UUID.t(), keyword()) :: [Plan.t()]
@spec list_plans_for_conversation(Ecto.UUID.t(), keyword()) :: [Plan.t()]
@spec get_plan!(Ecto.UUID.t()) :: Plan.t()
@spec get_draft_plan(atom(), Ecto.UUID.t()) :: Plan.t() | nil  # waits for the person. A new draft replaces it
@spec approval_message(Plan.t()) :: String.t()  # what the chat keeps when the person approves
@spec get_active_plan(subject()) :: Plan.t() | nil
@spec get_active_plan_for_conversation(Ecto.UUID.t()) :: Plan.t() | nil
@spec list_tasks(Plan.t()) :: [PlanTask.t()]
@spec get_task!(Ecto.UUID.t()) :: PlanTask.t()

@spec create_draft_plan(subject(), User.t() | nil, map()) ::
        {:ok, Plan.t()} | {:error, plan_error()}
@spec attach_run(Plan.t(), Ecto.UUID.t()) :: {:ok, Plan.t()} | {:error, Ecto.Changeset.t()}
@spec discard_plan(Ecto.UUID.t()) :: :ok  # the conversation keeps that it was discarded
@spec approve_plan(Plan.t(), map(), %{markdown_body: String.t()}) ::
        {:ok, Plan.t()} | {:error, plan_error()}
@spec mark_plan_running(Plan.t()) :: {:ok, Plan.t()} | {:error, plan_error()}
@spec mark_plan_done(Plan.t()) :: {:ok, Plan.t()} | {:error, plan_error()}
@spec mark_plan_failed(Plan.t(), String.t()) :: {:ok, Plan.t()} | {:error, plan_error()}
```

## State Machine

```
draft --approve_plan--> approved --mark_plan_running--> running
approved/running --mark_plan_done--> done
approved/running --mark_plan_failed--> failed
```

`done` and `failed` are terminal. `partial`, task-level running/done/failed, and
continuation plans were part of the removed project-level orchestrator and must
not be reintroduced here.

## Database

`plans.subject_id` is a STORED generated column:

```sql
COALESCE(api_id, flow_id, page_id, playground_id)
```

`project_id` remains required as a tenant/project anchor. The DB enforces:

- `plans_subject_type_check`: only `api`, `flow`, `page`, `playground`.
- `plans_subject_match`: exactly one matching artifact FK.
- `plans_one_active_per_subject_idx`: one active (`approved`/`running`) plan per artifact subject.
- `plan_tasks`: unique `(plan_id, order)` and `plan_id` cascade delete.

## Fixtures

`Blackboex.PlansFixtures` is auto-imported via `DataCase` and `ConnCase`:

- `plan_fixture(attrs)` — defaults to a draft API plan; pass `:subject` for another artifact.
- `plan_task_fixture(attrs)` — ordered review step.
- `approved_plan_fixture(attrs)` — approved artifact plan with one review step.
- Named setups: `:create_plan`, `:create_plan_task`.
