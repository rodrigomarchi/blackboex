defmodule Blackboex.Repo.Migrations.LimitAiSpending do
  use Ecto.Migration

  # Costs are in millionths of a dollar: many calls cost less than a cent
  @costs [
    llm_usage: :cost,
    agent_runs: :cost,
    agent_events: :cost,
    node_steps: :cost,
    agent_conversations: :total_cost
  ]

  def change do
    for {table, name} <- @costs do
      cents = :"#{name}_cents"
      micros = :"#{name}_micros"
      rename table(table), cents, to: micros

      execute "ALTER TABLE #{table} ALTER COLUMN #{micros} TYPE bigint USING #{micros}::bigint * 10000",
              "ALTER TABLE #{table} ALTER COLUMN #{micros} TYPE integer USING (#{micros} / 10000)::integer"
    end

    alter table(:projects) do
      add :ai_limit_micros, :bigint
    end

    alter table(:flows) do
      add :ai_limit_micros, :bigint
    end

    # What a project spent stays when its flow or its chat goes away
    alter table(:llm_usage) do
      add :flow_id, references(:flows, type: :binary_id, on_delete: :nilify_all)
      add :interface_id, references(:interfaces, type: :binary_id, on_delete: :nilify_all)
    end

    # Each call with a limit adds up the month, so the index has the numbers
    drop index(:llm_usage, [:project_id, :inserted_at])
    create index(:llm_usage, [:project_id, :inserted_at], include: [:cost_micros])
    create index(:llm_usage, [:flow_id, :inserted_at], include: [:cost_micros])
    create index(:llm_usage, [:interface_id])
  end
end
