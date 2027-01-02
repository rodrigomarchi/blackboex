defmodule Blackboex.Repo.Migrations.WaitUntilOfSteps do
  use Ecto.Migration

  def change do
    alter table(:node_executions) do
      add :wait_until, :utc_datetime_usec
    end
  end
end
