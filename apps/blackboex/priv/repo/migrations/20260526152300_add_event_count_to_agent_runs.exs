defmodule Blackboex.Repo.Migrations.AddEventCountToAgentRuns do
  use Ecto.Migration

  def change do
    alter table(:page_runs) do
      add :event_count, :integer, null: false, default: 0
    end

    alter table(:flow_runs) do
      add :event_count, :integer, null: false, default: 0
    end

    alter table(:playground_runs) do
      add :event_count, :integer, null: false, default: 0
    end

    alter table(:project_runs) do
      add :event_count, :integer, null: false, default: 0
    end
  end
end
