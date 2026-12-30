defmodule Blackboex.Repo.Migrations.AddLoginInTwoSteps do
  use Ecto.Migration

  def change do
    create table(:login_devices, primary_key: false) do
      add :user_id, references(:users, on_delete: :delete_all), primary_key: true
      add :secret, :binary, null: false
      add :recovery_codes, {:array, :binary}, null: false, default: []
      add :last_period, :bigint, null: false
      add :failures, :integer, null: false, default: 0
      add :failed_at, :utc_datetime_usec

      timestamps(type: :utc_datetime_usec)
    end

    alter table(:organizations) do
      add :require_two_steps, :boolean, null: false, default: false
    end
  end
end
