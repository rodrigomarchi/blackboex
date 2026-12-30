defmodule Blackboex.Repo.Migrations.AddChatToInterfaces do
  use Ecto.Migration

  def change do
    alter table(:interfaces) do
      add :greeting, :text
      add :suggestions, {:array, :string}, null: false, default: []
    end

    alter table(:flow_executions) do
      add :conversation_id, :binary_id
    end

    create index(:flow_executions, [:interface_id, :conversation_id, :inserted_at])
  end
end
