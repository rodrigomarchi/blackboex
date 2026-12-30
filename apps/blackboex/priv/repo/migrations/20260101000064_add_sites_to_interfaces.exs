defmodule Blackboex.Repo.Migrations.AddSitesToInterfaces do
  use Ecto.Migration

  def change do
    alter table(:interfaces) do
      add :sites, {:array, :string}, null: false, default: []
    end
  end
end
