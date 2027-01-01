defmodule Blackboex.Repo.Migrations.UsersWithoutPreferences do
  use Ecto.Migration

  # They only kept which branches of the menu were open, and the menu has no branches now
  def change do
    alter table(:users) do
      remove :preferences, :map, null: false, default: %{}
    end
  end
end
