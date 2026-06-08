defmodule Blackboex.Repo.Migrations.CreateApiEditProposals do
  use Ecto.Migration

  def change do
    create table(:api_edit_proposals, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :api_id, references(:apis, type: :binary_id, on_delete: :delete_all), null: false

      add :organization_id, references(:organizations, type: :binary_id, on_delete: :delete_all),
        null: false

      add :project_id, references(:projects, type: :binary_id, on_delete: :delete_all),
        null: false

      add :run_id, references(:agent_runs, type: :binary_id, on_delete: :delete_all), null: false

      add :created_by_id, references(:users, on_delete: :nilify_all)
      add :resolved_by_id, references(:users, on_delete: :nilify_all)

      add :status, :string, null: false, default: "pending"
      add :files, :jsonb, null: false, default: "[]"
      add :api_attrs, :map, null: false, default: %{}
      add :summary, :text
      add :validation_metadata, :map, null: false, default: %{}
      add :resolved_at, :utc_datetime_usec

      timestamps()
    end

    create unique_index(:api_edit_proposals, [:run_id])
    create index(:api_edit_proposals, [:api_id, :status])
    create index(:api_edit_proposals, [:organization_id, :status])
    create index(:api_edit_proposals, [:project_id, :status])
    create index(:api_edit_proposals, [:created_by_id])
    create index(:api_edit_proposals, [:resolved_by_id])
  end
end
