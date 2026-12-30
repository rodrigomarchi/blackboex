defmodule Blackboex.Repo.Migrations.CreateQuality do
  use Ecto.Migration

  @owners "num_nonnulls(execution_id, row_id, document_id) = 1"
  @owners_with_cases "num_nonnulls(execution_id, row_id, document_id, case_id) = 1"

  def change do
    # What the outside answers in a test, by step or by tool of a step
    alter table(:flow_executions) do
      add :answers, :map, null: false, default: %{}
    end

    create table(:quality_cases, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :flow_id, references(:flows, type: :binary_id, on_delete: :delete_all), null: false

      add :project_id, references(:projects, type: :binary_id, on_delete: :delete_all),
        null: false

      add :name, :string, null: false
      add :input, :map
      add :request, :map
      add :answers, :map, null: false, default: %{}
      add :checks, :map, null: false, default: "[]"
      add :created_by_id, references(:users, on_delete: :nilify_all)
      timestamps(type: :utc_datetime_usec)
    end

    create index(:quality_cases, [:flow_id, :inserted_at])
    create index(:quality_cases, [:project_id])
    create index(:quality_cases, [:created_by_id])

    create table(:quality_runs, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :flow_id, references(:flows, type: :binary_id, on_delete: :delete_all), null: false

      add :project_id, references(:projects, type: :binary_id, on_delete: :delete_all),
        null: false

      add :version, :integer, null: false
      add :status, :string, null: false, default: "running"
      add :total, :integer, null: false
      add :passed, :integer, null: false, default: 0
      add :cost_micros, :bigint, null: false, default: 0
      add :finished_at, :utc_datetime_usec
      add :created_by_id, references(:users, on_delete: :nilify_all)
      timestamps(type: :utc_datetime_usec)
    end

    create index(:quality_runs, [:flow_id, :inserted_at])
    create index(:quality_runs, [:project_id, :inserted_at])
    create index(:quality_runs, [:created_by_id])

    create table(:quality_results, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :run_id, references(:quality_runs, type: :binary_id, on_delete: :delete_all),
        null: false

      add :case_id, references(:quality_cases, type: :binary_id, on_delete: :delete_all),
        null: false

      add :execution_id, references(:flow_executions, type: :binary_id, on_delete: :nilify_all)
      add :status, :string, null: false, default: "waiting"
      add :output, :map
      add :error, :text
      add :checks, :map, null: false, default: "[]"
      add :cost_micros, :bigint, null: false, default: 0
      add :duration_ms, :integer
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:quality_results, [:run_id, :case_id])
    create index(:quality_results, [:case_id])
    create index(:quality_results, [:execution_id])

    alter table(:file_uses) do
      add :case_id, references(:quality_cases, type: :binary_id, on_delete: :delete_all)
    end

    create unique_index(:file_uses, [:file_id, :case_id])
    create index(:file_uses, [:case_id])
    drop constraint(:file_uses, :file_uses_one_owner, check: @owners)
    create constraint(:file_uses, :file_uses_one_owner, check: @owners_with_cases)
  end
end
