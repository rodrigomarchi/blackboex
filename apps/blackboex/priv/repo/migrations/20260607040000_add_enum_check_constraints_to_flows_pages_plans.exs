defmodule Blackboex.Repo.Migrations.AddEnumCheckConstraintsToFlowsPagesPlans do
  use Ecto.Migration

  # DB-level CHECK constraints backing the remaining stringly-typed enum fields
  # (plano §1.4.3), mirroring each schema's @valid_* lists exactly. The changesets
  # already enforce these via validate_inclusion/3; the CHECK is the backstop for
  # raw writes (admin, `bin/blackboex eval`). `col IN (...)` lets NULL through,
  # which is fine — every column here is NOT NULL.

  def up do
    create constraint(:flows, :flows_status_check,
             check: "status IN ('draft','active','archived')"
           )

    create constraint(:pages, :pages_status_check, check: "status IN ('draft','published')")

    create constraint(:plans, :plans_status_check,
             check: "status IN ('draft','approved','running','done','partial','failed')"
           )

    create constraint(:plan_tasks, :plan_tasks_status_check,
             check: "status IN ('pending','running','done','failed','skipped')"
           )

    create constraint(:plan_tasks, :plan_tasks_artifact_type_check,
             check: "artifact_type IN ('api','flow','page','playground')"
           )

    create constraint(:plan_tasks, :plan_tasks_action_check, check: "action IN ('create','edit')")
  end

  def down do
    drop constraint(:flows, :flows_status_check)
    drop constraint(:pages, :pages_status_check)
    drop constraint(:plans, :plans_status_check)
    drop constraint(:plan_tasks, :plan_tasks_status_check)
    drop constraint(:plan_tasks, :plan_tasks_artifact_type_check)
    drop constraint(:plan_tasks, :plan_tasks_action_check)
  end
end
