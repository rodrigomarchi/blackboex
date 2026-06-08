defmodule Blackboex.Repo.Migrations.CreatePlaygrounds do
  use Ecto.Migration

  def change do
    create table(:playgrounds, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :name, :string, null: false
      add :slug, :string, null: false
      add :description, :string
      add :code, :text, default: ""
      add :last_output, :text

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
      add :sample_uuid, :uuid
      add :sample_manifest_version, :string

      timestamps()
    end

    create unique_index(:playgrounds, [:project_id, :slug])
    create index(:playgrounds, [:organization_id])
    create index(:playgrounds, [:user_id])
    create index(:playgrounds, [:project_id, :organization_id])
    create index(:playgrounds, [:organization_id, :updated_at])
    create index(:playgrounds, [:project_id, :updated_at])
    create index(:playgrounds, [:project_id, :name])

    create unique_index(:playgrounds, [:project_id, :sample_uuid],
             where: "sample_uuid IS NOT NULL",
             name: :playgrounds_project_id_sample_uuid_index
           )
  end
end
