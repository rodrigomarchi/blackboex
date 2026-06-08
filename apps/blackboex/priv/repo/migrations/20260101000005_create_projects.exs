defmodule Blackboex.Repo.Migrations.CreateProjects do
  use Ecto.Migration

  def change do
    create table(:projects, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :organization_id, references(:organizations, type: :binary_id, on_delete: :delete_all),
        null: false

      add :name, :string, null: false
      add :slug, :string, null: false
      add :description, :text

      add :sample_workspace, :boolean, null: false, default: false
      add :sample_manifest_version, :string
      add :sample_synced_at, :utc_datetime

      timestamps()
    end

    create unique_index(:projects, [:organization_id, :slug])
    create index(:projects, [:organization_id])
    create index(:projects, [:sample_workspace])

    # Required by the composite tenant FK `(project_id, organization_id)` on apis,
    # flows, pages, playgrounds, agent_conversations, agent_runs.
    create unique_index(:projects, [:id, :organization_id])
  end
end
