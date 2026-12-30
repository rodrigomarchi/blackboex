defmodule Blackboex.Repo.Migrations.OneAuditLog do
  use Ecto.Migration

  def change do
    drop table(:versions)
    drop table(:audit_logs)

    create table(:audit_logs, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :action, :text, null: false
      # What it was about. It may not exist anymore, so nothing here points to it
      add :thing_id, :text
      add :name, :text
      add :detail, :text
      add :project_id, :binary_id
      add :organization_id, references(:organizations, type: :binary_id, on_delete: :delete_all)
      add :user_id, references(:users, on_delete: :nilify_all)
      add :ip_address, :text

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create index(:audit_logs, [:organization_id, :inserted_at])
    create index(:audit_logs, [:user_id, :inserted_at])

    alter table(:organizations) do
      add :activity_days, :integer, default: 365
    end
  end
end
