defmodule Blackboex.Repo.Migrations.CreateFiles do
  use Ecto.Migration

  def change do
    create table(:files, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :project_id, references(:projects, type: :binary_id, on_delete: :delete_all),
        null: false

      add :name, :string, null: false
      add :content_type, :string, null: false
      add :size, :bigint, null: false
      add :source, :string, null: false
      add :kept, :boolean, null: false, default: false
      add :created_by_id, references(:users, on_delete: :nilify_all)
      add :link_token, :string
      add :link_expires_at, :utc_datetime_usec

      timestamps(type: :utc_datetime_usec)
    end

    create index(:files, [:project_id, :inserted_at])
    create index(:files, [:created_by_id])
    create unique_index(:files, [:link_token])

    # The content, in pieces, so nobody needs all of it in memory. It arrives before its file:
    # until somebody saves the file, `file_id` is empty. What the file is goes away with it
    create table(:file_chunks, primary_key: false) do
      add :content_id, :binary_id, primary_key: true
      add :position, :integer, primary_key: true

      add :project_id, references(:projects, type: :binary_id, on_delete: :delete_all),
        null: false

      add :file_id, references(:files, type: :binary_id, on_delete: :delete_all)
      add :size, :integer, null: false
      add :data, :binary, null: false
      add :inserted_at, :utc_datetime_usec, null: false
    end

    create index(:file_chunks, [:project_id])
    create index(:file_chunks, [:file_id])
    create index(:file_chunks, [:inserted_at], where: "file_id IS NULL")

    # Photos and PDF files are already compressed
    execute "ALTER TABLE file_chunks ALTER COLUMN data SET STORAGE EXTERNAL", ""

    # What still needs a file. When nothing does, `Files.clean/0` deletes it
    create table(:file_uses) do
      add :file_id, references(:files, type: :binary_id, on_delete: :delete_all), null: false
      add :execution_id, references(:flow_executions, type: :binary_id, on_delete: :delete_all)
      add :row_id, references(:data_rows, type: :binary_id, on_delete: :delete_all)
    end

    create unique_index(:file_uses, [:file_id, :execution_id])
    create unique_index(:file_uses, [:file_id, :row_id])
    create index(:file_uses, [:execution_id])
    create index(:file_uses, [:row_id])

    create constraint(:file_uses, :file_uses_one_owner,
             check: "num_nonnulls(execution_id, row_id) = 1"
           )
  end
end
