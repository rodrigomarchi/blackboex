defmodule Blackboex.Repo.Migrations.CreateArtifactProposals do
  use Ecto.Migration

  def change do
    create table(:artifact_proposals, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :subject_type, :string, null: false
      add :api_id, references(:apis, type: :binary_id, on_delete: :delete_all)
      add :flow_id, references(:flows, type: :binary_id, on_delete: :delete_all)
      add :page_id, references(:pages, type: :binary_id, on_delete: :delete_all)
      add :playground_id, references(:playgrounds, type: :binary_id, on_delete: :delete_all)

      add :subject_id, :binary_id,
        generated: "ALWAYS AS (COALESCE(api_id, flow_id, page_id, playground_id)) STORED"

      add :organization_id, references(:organizations, type: :binary_id, on_delete: :delete_all),
        null: false

      add :project_id, references(:projects, type: :binary_id, on_delete: :delete_all),
        null: false

      add :run_id, references(:agent_runs, type: :binary_id, on_delete: :delete_all), null: false

      add :created_by_id, references(:users, type: :id, on_delete: :nilify_all), null: false
      add :resolved_by_id, references(:users, type: :id, on_delete: :nilify_all)

      add :status, :string, null: false, default: "pending"
      add :summary, :text
      add :payload, :map, null: false, default: %{}
      add :validation_metadata, :map, null: false, default: %{}
      add :resolved_at, :utc_datetime_usec

      timestamps(type: :utc_datetime_usec)
    end

    create constraint(:artifact_proposals, :artifact_proposals_subject_match,
             check: """
             (
               (subject_type = 'api' AND api_id IS NOT NULL AND flow_id IS NULL AND page_id IS NULL AND playground_id IS NULL) OR
               (subject_type = 'flow' AND flow_id IS NOT NULL AND api_id IS NULL AND page_id IS NULL AND playground_id IS NULL) OR
               (subject_type = 'page' AND page_id IS NOT NULL AND api_id IS NULL AND flow_id IS NULL AND playground_id IS NULL) OR
               (subject_type = 'playground' AND playground_id IS NOT NULL AND api_id IS NULL AND flow_id IS NULL AND page_id IS NULL)
             )
             """
           )

    create constraint(:artifact_proposals, :artifact_proposals_subject_type_check,
             check: "subject_type IN ('api', 'flow', 'page', 'playground')"
           )

    create constraint(:artifact_proposals, :artifact_proposals_status_check,
             check: "status IN ('pending', 'accepted', 'rejected', 'superseded')"
           )

    create unique_index(:artifact_proposals, [:run_id])
    create index(:artifact_proposals, [:subject_type, :subject_id, :status])
    create index(:artifact_proposals, [:api_id, :status])
    create index(:artifact_proposals, [:flow_id, :status])
    create index(:artifact_proposals, [:page_id, :status])
    create index(:artifact_proposals, [:playground_id, :status])
    create index(:artifact_proposals, [:organization_id, :status])
    create index(:artifact_proposals, [:project_id, :status])
    create index(:artifact_proposals, [:created_by_id])
    create index(:artifact_proposals, [:resolved_by_id])
  end
end
