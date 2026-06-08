defmodule Blackboex.Repo.Migrations.CreateApiFileRevisions do
  use Ecto.Migration

  def change do
    create table(:api_file_revisions, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :api_file_id, references(:api_files, type: :binary_id, on_delete: :delete_all),
        null: false

      add :content, :text, null: false
      add :diff, :text
      add :message, :string
      add :source, :string, null: false
      add :revision_number, :integer, null: false
      add :created_by_id, references(:users, on_delete: :nilify_all)

      timestamps(updated_at: false)
    end

    create unique_index(:api_file_revisions, [:api_file_id, :revision_number])
    create index(:api_file_revisions, [:api_file_id])
    create index(:api_file_revisions, [:created_by_id])
  end
end
