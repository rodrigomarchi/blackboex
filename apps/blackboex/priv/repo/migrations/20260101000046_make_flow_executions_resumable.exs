defmodule Blackboex.Repo.Migrations.MakeFlowExecutionsResumable do
  use Ecto.Migration

  def change do
    alter table(:flow_executions) do
      remove :halted_state, :binary
      add :definition, :map
      add :lease_until, :utc_datetime_usec
      add :recoveries, :integer, null: false, default: 0
      add :parent_node_id, :string

      add :parent_execution_id,
          references(:flow_executions, type: :binary_id, on_delete: :delete_all)
    end

    create unique_index(:flow_executions, [:parent_execution_id, :parent_node_id])
    create index(:flow_executions, [:lease_until], where: "status = 'running'")

    alter table(:node_executions) do
      remove :input, :map
      add :wait_event_type, :string
    end
  end
end
