defmodule Blackboex.Repo.Migrations.ChatsCanAcceptFiles do
  use Ecto.Migration

  def change do
    alter table(:interfaces) do
      add :accept_files, :boolean, null: false, default: false
    end
  end
end
