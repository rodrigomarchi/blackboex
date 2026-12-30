defmodule Blackboex.Repo.Migrations.CreateFlowVersionsAndReruns do
  use Ecto.Migration

  def change do
    create table(:flow_versions, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :flow_id, references(:flows, type: :binary_id, on_delete: :delete_all), null: false
      add :number, :integer, null: false
      add :definition, :map, null: false
      add :origin, :string, null: false
      add :summary, :text
      add :created_by_id, references(:users, on_delete: :nilify_all)

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create unique_index(:flow_versions, [:flow_id, :number])
    create index(:flow_versions, [:created_by_id])

    # The first change of a flow that already exists must not lose what it had
    execute(
      """
      INSERT INTO flow_versions (id, flow_id, number, definition, origin, created_by_id, inserted_at)
      SELECT gen_random_uuid(), id, 1, definition, 'created', user_id, updated_at
      FROM flows WHERE definition IS NOT NULL AND definition <> '{}'::jsonb
      """,
      ""
    )

    alter table(:flow_executions) do
      add :kind, :string, null: false, default: "run"
      add :target_node_id, :string
      add :allowed_nodes, {:array, :string}, null: false, default: []

      add :source_execution_id,
          references(:flow_executions, type: :binary_id, on_delete: :nilify_all)
    end

    create index(:flow_executions, [:source_execution_id])

    alter table(:node_executions) do
      add :reused, :boolean, null: false, default: false
    end
  end
end
