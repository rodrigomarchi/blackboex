defmodule Blackboex.Repo.Migrations.LookOfInterfaces do
  use Ecto.Migration

  def change do
    alter table(:interfaces) do
      add :look, :text, null: false, default: "dark"
    end
  end
end
