defmodule Blackboex.Repo.Migrations.UndoOfSteps do
  use Ecto.Migration

  def change do
    alter table(:node_executions) do
      add :undone, :boolean
      add :undo_error, :text
    end
  end
end
