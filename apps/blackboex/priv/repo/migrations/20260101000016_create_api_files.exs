defmodule Blackboex.Repo.Migrations.CreateApiFiles do
  use Ecto.Migration

  def change do
    create table(:api_files, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :api_id, references(:apis, type: :binary_id, on_delete: :delete_all), null: false
      add :path, :string, null: false
      add :content, :text
      add :file_type, :string, null: false

      timestamps()
    end

    create unique_index(:api_files, [:api_id, :path])
    create index(:api_files, [:api_id])
  end
end
