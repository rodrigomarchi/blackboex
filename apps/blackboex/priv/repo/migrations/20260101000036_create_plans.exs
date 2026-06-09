defmodule Blackboex.Repo.Migrations.CreatePlans do
  use Ecto.Migration

  def change do
    create table(:plans, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :subject_type, :string, null: false

      add :project_id, references(:projects, type: :binary_id, on_delete: :delete_all),
        null: false

      add :api_id, references(:apis, type: :binary_id, on_delete: :delete_all)
      add :flow_id, references(:flows, type: :binary_id, on_delete: :delete_all)
      add :page_id, references(:pages, type: :binary_id, on_delete: :delete_all)
      add :playground_id, references(:playgrounds, type: :binary_id, on_delete: :delete_all)

      # Declared AFTER its referenced columns so the generated expression resolves.
      # subject_id == the artifact id for leaf subjects, project_id for project plans.
      add :subject_id, :binary_id,
        generated:
          "ALWAYS AS (COALESCE(api_id, flow_id, page_id, playground_id, project_id)) STORED"

      add :run_id, references(:agent_runs, type: :binary_id, on_delete: :nilify_all)
      add :parent_plan_id, references(:plans, type: :binary_id, on_delete: :nilify_all)

      add :status, :string, null: false, default: "draft"
      add :title, :string, null: false
      add :user_message, :text, null: false
      add :markdown_body, :text, null: false
      add :model_tier_caps, :map, null: false, default: %{}

      add :approved_by_user_id, references(:users, on_delete: :nilify_all)
      add :approved_at, :utc_datetime_usec
      add :failure_reason, :text

      timestamps(type: :utc_datetime_usec)
    end

    create constraint(:plans, :plans_subject_match,
             check: """
             (subject_type = 'api'        AND api_id IS NOT NULL AND flow_id IS NULL AND page_id IS NULL AND playground_id IS NULL) OR
             (subject_type = 'flow'       AND flow_id IS NOT NULL AND api_id IS NULL AND page_id IS NULL AND playground_id IS NULL) OR
             (subject_type = 'page'       AND page_id IS NOT NULL AND api_id IS NULL AND flow_id IS NULL AND playground_id IS NULL) OR
             (subject_type = 'playground' AND playground_id IS NOT NULL AND api_id IS NULL AND flow_id IS NULL AND page_id IS NULL) OR
             (subject_type = 'project'    AND api_id IS NULL AND flow_id IS NULL AND page_id IS NULL AND playground_id IS NULL)
             """
           )

    create constraint(:plans, :plans_subject_type_check,
             check: "subject_type IN ('api','flow','page','playground','project')"
           )

    create constraint(:plans, :plans_status_check,
             check: "status IN ('draft','approved','running','done','partial','failed')"
           )

    create index(:plans, [:subject_type, :subject_id, :status])
    create index(:plans, [:project_id])
    create index(:plans, [:run_id])
    create index(:plans, [:parent_plan_id])
    create index(:plans, [:approved_by_user_id])
    create index(:plans, [:api_id])
    create index(:plans, [:flow_id])
    create index(:plans, [:page_id])
    create index(:plans, [:playground_id])

    # At most one active (approved/running) plan per subject — a project plan
    # and an API plan for the same project do NOT block each other.
    create unique_index(:plans, [:subject_type, :subject_id],
             name: :plans_one_active_per_subject_idx,
             where: "status IN ('approved','running')"
           )
  end
end
