defmodule Blackboex.Repo.Migrations.CreateTables do
  use Ecto.Migration

  def change do
    create table(:data_tables, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :name, :string, null: false
      add :slug, :string, null: false
      add :description, :text
      add :columns, {:array, :map}, null: false, default: []

      add :organization_id,
          references(:organizations, type: :binary_id, on_delete: :delete_all),
          null: false

      # A table and its project always belong to the same organization
      add :project_id,
          references(:projects,
            type: :binary_id,
            on_delete: :delete_all,
            with: [organization_id: :organization_id],
            match: :full
          ),
          null: false

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:data_tables, [:project_id, :slug])
    create index(:data_tables, [:project_id, :organization_id])
    create index(:data_tables, [:organization_id])

    create table(:data_rows, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :table_id, references(:data_tables, type: :binary_id, on_delete: :delete_all),
        null: false

      add :data, :map, null: false, default: %{}

      timestamps(type: :utc_datetime_usec)
    end

    create index(:data_rows, [:table_id, :inserted_at, :id])
    create index(:data_rows, ["data jsonb_path_ops"], using: :gin)
  end
end
