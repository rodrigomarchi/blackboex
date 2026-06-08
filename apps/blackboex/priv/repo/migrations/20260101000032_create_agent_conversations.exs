defmodule Blackboex.Repo.Migrations.CreateAgentConversations do
  use Ecto.Migration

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

      # Declared AFTER its referenced columns so the generated expression resolves.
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
  end
end
