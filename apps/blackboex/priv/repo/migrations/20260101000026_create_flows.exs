defmodule Blackboex.Repo.Migrations.CreateFlows do
  use Ecto.Migration

  def change do
    create table(:flows, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :organization_id, references(:organizations, type: :binary_id, on_delete: :delete_all),
        null: false

      add :project_id,
          references(:projects,
            with: [organization_id: :organization_id],
            match: :full,
            type: :binary_id,
            on_delete: :delete_all
          ),
          null: false

      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :slug, :string, null: false
      add :description, :string
      add :status, :string, null: false, default: "draft"
      add :definition, :map, default: %{}
      add :sample_uuid, :uuid
      add :sample_manifest_version, :string

      timestamps()
    end

    create constraint(:flows, :flows_status_check,
             check: "status IN ('draft','active','archived')"
           )

    create unique_index(:flows, [:project_id, :slug])
    create index(:flows, [:project_id])
    create index(:flows, [:project_id, :organization_id])
    create index(:flows, [:user_id])
    create index(:flows, [:status])
    create index(:flows, [:organization_id, :inserted_at])
    create index(:flows, [:project_id, :inserted_at])
    create index(:flows, [:project_id, :name])

    create unique_index(:flows, [:project_id, :sample_uuid],
             where: "sample_uuid IS NOT NULL",
             name: :flows_project_id_sample_uuid_index
           )
  end
end
