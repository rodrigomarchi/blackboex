defmodule Blackboex.Repo.Migrations.CreatePages do
  use Ecto.Migration

  def change do
    create table(:pages, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :title, :string, null: false
      add :slug, :string, null: false
      add :content, :text, default: ""
      add :status, :string, null: false, default: "draft"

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
      add :parent_id, references(:pages, type: :binary_id, on_delete: :nilify_all)
      add :position, :integer, null: false, default: 0
      add :sample_uuid, :uuid
      add :sample_manifest_version, :string

      timestamps()
    end

    create constraint(:pages, :pages_status_check, check: "status IN ('draft','published')")

    create unique_index(:pages, [:project_id, :slug])
    create index(:pages, [:organization_id])
    create index(:pages, [:user_id])
    create index(:pages, [:project_id, :organization_id])
    create index(:pages, [:project_id, :parent_id, :position])
    create index(:pages, [:parent_id, :position])
    create index(:pages, [:organization_id, :updated_at])
    create index(:pages, [:project_id, :updated_at])

    create unique_index(:pages, [:project_id, :sample_uuid],
             where: "sample_uuid IS NOT NULL",
             name: :pages_project_id_sample_uuid_index
           )
  end
end
