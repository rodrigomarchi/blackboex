defmodule Blackboex.Repo.Migrations.CreateUsers do
  use Ecto.Migration

  def change do
    create table(:users) do
      add :email, :citext, null: false
      add :hashed_password, :string
      add :confirmed_at, :utc_datetime_usec
      add :is_platform_admin, :boolean, null: false, default: false
      add :preferences, :map, null: false, default: %{}

      add :last_organization_id,
          references(:organizations, type: :binary_id, on_delete: :nilify_all)

      add :last_project_id, references(:projects, type: :binary_id, on_delete: :nilify_all)

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:users, [:email])
    create index(:users, [:last_organization_id])
    create index(:users, [:last_project_id])
  end
end
