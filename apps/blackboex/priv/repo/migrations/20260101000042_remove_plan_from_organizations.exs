defmodule Blackboex.Repo.Migrations.RemovePlanFromOrganizations do
  use Ecto.Migration

  def change do
    alter table(:organizations) do
      remove :plan, :string, null: false, default: "free"
    end
  end
end
