defmodule Blackboex.Repo.Migrations.CreateFlowSchedules do
  use Ecto.Migration

  def change do
    create table(:flow_schedules, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :flow_id, references(:flows, type: :binary_id, on_delete: :delete_all), null: false
      add :cron, :string, null: false
      add :timezone, :string, null: false
      add :input, :map, null: false, default: %{}
      add :enabled, :boolean, null: false, default: true
      add :next_run_at, :utc_datetime_usec

      timestamps(type: :utc_datetime_usec)
    end

    create index(:flow_schedules, [:flow_id])
    create index(:flow_schedules, [:next_run_at], where: "next_run_at IS NOT NULL")

    alter table(:flows) do
      add :error_flow_id, references(:flows, type: :binary_id, on_delete: :nilify_all)
    end

    create index(:flows, [:error_flow_id])

    alter table(:flow_executions) do
      add :schedule_id, references(:flow_schedules, type: :binary_id, on_delete: :nilify_all)

      add :failed_execution_id,
          references(:flow_executions, type: :binary_id, on_delete: :nilify_all)
    end

    create index(:flow_executions, [:schedule_id, :inserted_at])
    create index(:flow_executions, [:failed_execution_id])
  end
end
