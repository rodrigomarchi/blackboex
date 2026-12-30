defmodule Blackboex.Repo.Migrations.CreateInterfaces do
  use Ecto.Migration

  def change do
    create table(:interfaces, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :flow_id, references(:flows, type: :binary_id, on_delete: :delete_all), null: false
      add :kind, :string, null: false
      add :token, :string, null: false
      add :title, :string, null: false
      add :description, :text
      add :color, :string, null: false
      add :access, :string, null: false
      add :hourly_limit, :integer, null: false
      add :published, :boolean, null: false, default: false
      add :fields, {:array, :map}, null: false, default: []
      add :submit_label, :string
      add :ending, :string
      add :done_message, :text

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:interfaces, [:flow_id, :kind])
    create unique_index(:interfaces, [:token])

    alter table(:flow_executions) do
      add :interface_id, references(:interfaces, type: :binary_id, on_delete: :nilify_all)
    end

    create index(:flow_executions, [:interface_id, :inserted_at])
  end
end
