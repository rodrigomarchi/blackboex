defmodule Blackboex.Repo.Migrations.AddHistoryDaysToProjects do
  use Ecto.Migration

  def up do
    alter table(:projects) do
      add :history_days, :integer, default: 90
    end

    create constraint(:projects, :projects_history_days_check,
             check: "history_days IN (30, 90, 180, 365)"
           )

    # The guide shows executions of the examples
    execute "UPDATE projects SET history_days = NULL WHERE sample_workspace"

    create index(:agent_runs, [:project_id, :inserted_at])
    drop index(:flow_executions, [:project_id])
    drop index(:invocation_logs, [:project_id])
  end
end
