defmodule Blackboex.Repo.Migrations.CreateAgentConversations do
  use Ecto.Migration

  # Fase 2 of the agent-unification plan (§2.1): the unified conversation model
  # that will replace the 15 per-agent tables. GOLDEN RULE: this migration only
  # ADDS the three new tables; the old tables stay until Fase 5.
  #
  # Polymorphism with real referential integrity: one typed, nullable FK column
  # per subject (all ON DELETE CASCADE) + a STORED generated `subject_id`
  # (COALESCE of the subject FKs / project_id) for uniform addressing + a CHECK
  # guaranteeing exactly one subject coherent with `subject_type`. Tenant
  # coherence is DB-enforced by the composite FK `(project_id, organization_id) ->
  # projects(id, organization_id)` (reuses the unique index added in Fase 1).
  #
  # Conventions follow the repo: binary_id PK without a DB default (app-side
  # UUID), `timestamps()`, point-in-time columns as :utc_datetime_usec, and
  # immutable events with an explicit `inserted_at` default. The run_type /
  # event_type / role enum CHECK constraints are deferred to the schema slice
  # (where the Ecto.Enum value lists are defined), mirroring §2.1's SQL which only
  # ships the subject-match + status CHECKs here.

  def change do
    create table(:agent_conversations, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :subject_type, :string, null: false

      add :organization_id,
          references(:organizations, type: :binary_id, on_delete: :delete_all),
          null: false

      add :project_id,
          references(:projects,
            with: [organization_id: :organization_id],
            match: :full,
            type: :binary_id,
            on_delete: :delete_all
          ),
          null: false

      add :api_id, references(:apis, type: :binary_id, on_delete: :delete_all)
      add :flow_id, references(:flows, type: :binary_id, on_delete: :delete_all)
      add :page_id, references(:pages, type: :binary_id, on_delete: :delete_all)
      add :playground_id, references(:playgrounds, type: :binary_id, on_delete: :delete_all)

      add :subject_id, :binary_id,
        generated:
          "ALWAYS AS (COALESCE(api_id, flow_id, page_id, playground_id, project_id)) STORED"

      add :status, :string, null: false, default: "active"
      add :archived_at, :utc_datetime_usec
      add :title, :string
      add :total_runs, :integer, null: false, default: 0
      add :total_events, :integer, null: false, default: 0
      add :total_input_tokens, :integer, null: false, default: 0
      add :total_output_tokens, :integer, null: false, default: 0
      add :total_cost_cents, :integer, null: false, default: 0

      timestamps()
    end

    create constraint(:agent_conversations, :agent_conversations_subject_match,
             check: """
             (subject_type = 'api'        AND api_id IS NOT NULL AND flow_id IS NULL AND page_id IS NULL AND playground_id IS NULL) OR
             (subject_type = 'flow'       AND flow_id IS NOT NULL AND api_id IS NULL AND page_id IS NULL AND playground_id IS NULL) OR
             (subject_type = 'page'       AND page_id IS NOT NULL AND api_id IS NULL AND flow_id IS NULL AND playground_id IS NULL) OR
             (subject_type = 'playground' AND playground_id IS NOT NULL AND api_id IS NULL AND flow_id IS NULL AND page_id IS NULL) OR
             (subject_type = 'project'    AND api_id IS NULL AND flow_id IS NULL AND page_id IS NULL AND playground_id IS NULL)
             """
           )

    create constraint(:agent_conversations, :agent_conversations_status_chk,
             check: "status IN ('active','archived')"
           )

    create unique_index(:agent_conversations, [:subject_type, :subject_id],
             where: "status = 'active'",
             name: :agent_conversations_unique_active
           )

    create index(:agent_conversations, [:organization_id])
    create index(:agent_conversations, [:project_id, :organization_id])
    create index(:agent_conversations, [:api_id])
    create index(:agent_conversations, [:flow_id])
    create index(:agent_conversations, [:page_id])
    create index(:agent_conversations, [:playground_id])

    create table(:agent_runs, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :conversation_id,
          references(:agent_conversations, type: :binary_id, on_delete: :delete_all),
          null: false

      add :subject_type, :string, null: false
      add :subject_id, :binary_id, null: false

      add :organization_id,
          references(:organizations, type: :binary_id, on_delete: :delete_all),
          null: false

      add :project_id,
          references(:projects,
            with: [organization_id: :organization_id],
            match: :full,
            type: :binary_id,
            on_delete: :delete_all
          ),
          null: false

      add :user_id, references(:users, on_delete: :restrict), null: false
      add :run_type, :string, null: false
      add :status, :string, null: false, default: "pending"
      add :trigger_message, :text
      add :run_summary, :text
      add :error_message, :text
      add :iteration_count, :integer, null: false, default: 0
      add :event_count, :integer, null: false, default: 0
      add :input_tokens, :integer, null: false, default: 0
      add :output_tokens, :integer, null: false, default: 0
      add :cost_cents, :integer, null: false, default: 0
      add :model, :string
      add :fallback_model, :string
      add :started_at, :utc_datetime_usec
      add :completed_at, :utc_datetime_usec
      add :duration_ms, :integer
      add :input, :map, null: false, default: %{}
      add :output, :map, null: false, default: %{}
      add :api_version_id, references(:api_versions, type: :binary_id, on_delete: :nilify_all)

      timestamps()
    end

    create constraint(:agent_runs, :agent_runs_status_chk,
             check: "status IN ('pending','running','completed','failed','cancelled','partial')"
           )

    create index(:agent_runs, [:conversation_id])
    create index(:agent_runs, [:subject_type, :subject_id, :inserted_at])
    create index(:agent_runs, [:status, :updated_at])
    create index(:agent_runs, [:user_id])
    create index(:agent_runs, [:organization_id])
    create index(:agent_runs, [:project_id, :organization_id])
    create index(:agent_runs, [:api_version_id])

    create table(:agent_events, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :run_id, references(:agent_runs, type: :binary_id, on_delete: :delete_all), null: false

      add :conversation_id,
          references(:agent_conversations, type: :binary_id, on_delete: :delete_all),
          null: false

      add :sequence, :integer, null: false
      add :event_type, :string, null: false
      add :role, :string
      add :content, :text
      add :tool_name, :string
      add :tool_input, :map
      add :tool_output, :map
      add :tool_success, :boolean
      add :tool_duration_ms, :integer
      add :code_snapshot, :text
      add :test_snapshot, :text
      add :input_tokens, :integer
      add :output_tokens, :integer
      add :cost_cents, :integer
      add :metadata, :map, null: false, default: %{}
      add :inserted_at, :utc_datetime_usec, null: false, default: fragment("now()")
    end

    create unique_index(:agent_events, [:run_id, :sequence], name: :agent_events_run_sequence_idx)

    create index(:agent_events, [:conversation_id, :inserted_at])
    create index(:agent_events, [:tool_name], where: "tool_name IS NOT NULL")
  end
end
