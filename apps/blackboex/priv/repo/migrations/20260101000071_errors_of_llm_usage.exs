defmodule Blackboex.Repo.Migrations.ErrorsOfLlmUsage do
  use Ecto.Migration

  def change do
    alter table(:llm_usage) do
      add :error, :text
    end
  end
end
