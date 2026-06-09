defmodule Blackboex.Repo.Migrations.RemoveProjectAgent do
  use Ecto.Migration

  def up do
    execute("""
    DO $$
    BEGIN
      IF to_regclass('public.oban_jobs') IS NOT NULL THEN
        DELETE FROM oban_jobs
        WHERE queue = 'project_orchestration'
           OR worker LIKE 'Blackboex.ProjectAgent.%'
           OR worker LIKE 'Elixir.Blackboex.ProjectAgent.%';
      END IF;
    END $$;
    """)

    execute("DELETE FROM plans WHERE subject_type = 'project'")
    execute("DELETE FROM agent_runs WHERE subject_type = 'project'")
    execute("DELETE FROM agent_conversations WHERE subject_type = 'project'")
    execute("DELETE FROM project_env_vars WHERE name = 'FEATURE_PROJECT_AGENT'")

    execute("""
    UPDATE plans
    SET status = 'failed',
        failure_reason = COALESCE(failure_reason, 'Plan ended before project-agent removal')
    WHERE status = 'partial'
    """)

    drop_if_exists constraint(:agent_conversations, :agent_conversations_subject_match)

    drop_if_exists index(:agent_conversations, [:subject_type, :subject_id],
                     name: :agent_conversations_unique_active
                   )

    execute("ALTER TABLE agent_conversations DROP COLUMN subject_id")

    execute("""
    ALTER TABLE agent_conversations
    ADD COLUMN subject_id uuid
    GENERATED ALWAYS AS (COALESCE(api_id, flow_id, page_id, playground_id)) STORED
    """)

    create constraint(:agent_conversations, :agent_conversations_subject_match,
             check: """
             (subject_type = 'api'        AND api_id IS NOT NULL AND flow_id IS NULL AND page_id IS NULL AND playground_id IS NULL) OR
             (subject_type = 'flow'       AND flow_id IS NOT NULL AND api_id IS NULL AND page_id IS NULL AND playground_id IS NULL) OR
             (subject_type = 'page'       AND page_id IS NOT NULL AND api_id IS NULL AND flow_id IS NULL AND playground_id IS NULL) OR
             (subject_type = 'playground' AND playground_id IS NOT NULL AND api_id IS NULL AND flow_id IS NULL AND page_id IS NULL)
             """
           )

    create unique_index(:agent_conversations, [:subject_type, :subject_id],
             where: "status = 'active'",
             name: :agent_conversations_unique_active
           )

    create constraint(:agent_runs, :agent_runs_subject_type_check,
             check: "subject_type IN ('api','flow','page','playground')"
           )

    drop_if_exists constraint(:plans, :plans_subject_match)
    drop_if_exists constraint(:plans, :plans_subject_type_check)
    drop_if_exists constraint(:plans, :plans_status_check)

    drop_if_exists index(:plans, [:subject_type, :subject_id, :status])

    drop_if_exists index(:plans, [:subject_type, :subject_id],
                     name: :plans_one_active_per_subject_idx
                   )

    drop_if_exists index(:plans, [:parent_plan_id])

    execute("ALTER TABLE plans DROP COLUMN subject_id")

    alter table(:plans) do
      remove :parent_plan_id
      remove :model_tier_caps
    end

    execute("""
    ALTER TABLE plans
    ADD COLUMN subject_id uuid
    GENERATED ALWAYS AS (COALESCE(api_id, flow_id, page_id, playground_id)) STORED
    """)

    create constraint(:plans, :plans_subject_match,
             check: """
             (subject_type = 'api'        AND api_id IS NOT NULL AND flow_id IS NULL AND page_id IS NULL AND playground_id IS NULL) OR
             (subject_type = 'flow'       AND flow_id IS NOT NULL AND api_id IS NULL AND page_id IS NULL AND playground_id IS NULL) OR
             (subject_type = 'page'       AND page_id IS NOT NULL AND api_id IS NULL AND flow_id IS NULL AND playground_id IS NULL) OR
             (subject_type = 'playground' AND playground_id IS NOT NULL AND api_id IS NULL AND flow_id IS NULL AND page_id IS NULL)
             """
           )

    create constraint(:plans, :plans_subject_type_check,
             check: "subject_type IN ('api','flow','page','playground')"
           )

    create constraint(:plans, :plans_status_check,
             check: "status IN ('draft','approved','running','done','failed')"
           )

    create index(:plans, [:subject_type, :subject_id, :status])

    create unique_index(:plans, [:subject_type, :subject_id],
             name: :plans_one_active_per_subject_idx,
             where: "status IN ('approved','running')"
           )

    drop_if_exists constraint(:plan_tasks, :plan_tasks_kind_fields_check)
    drop_if_exists constraint(:plan_tasks, :plan_tasks_action_check)
    drop_if_exists constraint(:plan_tasks, :plan_tasks_artifact_type_check)
    drop_if_exists constraint(:plan_tasks, :plan_tasks_status_check)
    drop_if_exists constraint(:plan_tasks, :plan_tasks_kind_check)

    drop_if_exists index(:plan_tasks, [:plan_id, :status])
    drop_if_exists index(:plan_tasks, [:child_run_id])

    alter table(:plan_tasks) do
      remove :kind
      remove :artifact_type
      remove :action
      remove :target_artifact_id
      remove :params
      remove :status
      remove :child_run_id
      remove :error_message
      remove :started_at
      remove :finished_at
    end
  end

  def down do
    alter table(:plan_tasks) do
      add :kind, :string, null: false, default: "step"
      add :artifact_type, :string
      add :action, :string
      add :target_artifact_id, :binary_id
      add :params, :map, null: false, default: %{}
      add :status, :string, null: false, default: "pending"
      add :child_run_id, :binary_id
      add :error_message, :text
      add :started_at, :utc_datetime_usec
      add :finished_at, :utc_datetime_usec
    end

    create constraint(:plan_tasks, :plan_tasks_kind_check, check: "kind IN ('artifact','step')")

    create constraint(:plan_tasks, :plan_tasks_status_check,
             check: "status IN ('pending','running','done','failed','skipped')"
           )

    create constraint(:plan_tasks, :plan_tasks_artifact_type_check,
             check: "artifact_type IS NULL OR artifact_type IN ('api','flow','page','playground')"
           )

    create constraint(:plan_tasks, :plan_tasks_action_check,
             check: "action IS NULL OR action IN ('create','edit')"
           )

    create constraint(:plan_tasks, :plan_tasks_kind_fields_check,
             check:
               "(kind = 'step' AND artifact_type IS NULL AND action IS NULL) OR (kind = 'artifact' AND artifact_type IS NOT NULL AND action IS NOT NULL)"
           )

    create index(:plan_tasks, [:plan_id, :status])
    create index(:plan_tasks, [:child_run_id])

    drop_if_exists constraint(:plans, :plans_subject_match)
    drop_if_exists constraint(:plans, :plans_subject_type_check)
    drop_if_exists constraint(:plans, :plans_status_check)

    drop_if_exists index(:plans, [:subject_type, :subject_id, :status])

    drop_if_exists index(:plans, [:subject_type, :subject_id],
                     name: :plans_one_active_per_subject_idx
                   )

    execute("ALTER TABLE plans DROP COLUMN subject_id")

    alter table(:plans) do
      add :parent_plan_id, references(:plans, type: :binary_id, on_delete: :nilify_all)
      add :model_tier_caps, :map, null: false, default: %{}
    end

    execute("""
    ALTER TABLE plans
    ADD COLUMN subject_id uuid
    GENERATED ALWAYS AS (COALESCE(api_id, flow_id, page_id, playground_id, project_id)) STORED
    """)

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
    create index(:plans, [:parent_plan_id])

    create unique_index(:plans, [:subject_type, :subject_id],
             name: :plans_one_active_per_subject_idx,
             where: "status IN ('approved','running')"
           )

    drop_if_exists constraint(:agent_runs, :agent_runs_subject_type_check)

    drop_if_exists constraint(:agent_conversations, :agent_conversations_subject_match)

    drop_if_exists index(:agent_conversations, [:subject_type, :subject_id],
                     name: :agent_conversations_unique_active
                   )

    execute("ALTER TABLE agent_conversations DROP COLUMN subject_id")

    execute("""
    ALTER TABLE agent_conversations
    ADD COLUMN subject_id uuid
    GENERATED ALWAYS AS (COALESCE(api_id, flow_id, page_id, playground_id, project_id)) STORED
    """)

    create constraint(:agent_conversations, :agent_conversations_subject_match,
             check: """
             (subject_type = 'api'        AND api_id IS NOT NULL AND flow_id IS NULL AND page_id IS NULL AND playground_id IS NULL) OR
             (subject_type = 'flow'       AND flow_id IS NOT NULL AND api_id IS NULL AND page_id IS NULL AND playground_id IS NULL) OR
             (subject_type = 'page'       AND page_id IS NOT NULL AND api_id IS NULL AND flow_id IS NULL AND playground_id IS NULL) OR
             (subject_type = 'playground' AND playground_id IS NOT NULL AND api_id IS NULL AND flow_id IS NULL AND page_id IS NULL) OR
             (subject_type = 'project'    AND api_id IS NULL AND flow_id IS NULL AND page_id IS NULL AND playground_id IS NULL)
             """
           )

    create unique_index(:agent_conversations, [:subject_type, :subject_id],
             where: "status = 'active'",
             name: :agent_conversations_unique_active
           )
  end
end
