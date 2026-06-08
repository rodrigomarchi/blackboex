defmodule Blackboex.Repo.Migrations.CreateAgentRuns do
  use Ecto.Migration

  def change do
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

    create constraint(:agent_runs, :agent_runs_run_type_check,
             check:
               "run_type IN ('generation','edit','test_only','doc_only','generate','plan','execute')"
           )

    create index(:agent_runs, [:conversation_id])
    create index(:agent_runs, [:subject_type, :subject_id, :inserted_at])
    create index(:agent_runs, [:status, :updated_at])
    create index(:agent_runs, [:user_id])
    create index(:agent_runs, [:organization_id])
    create index(:agent_runs, [:project_id, :organization_id])
    create index(:agent_runs, [:api_version_id])
  end
end
