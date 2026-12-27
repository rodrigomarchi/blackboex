defmodule Blackboex.Repo.Migrations.SimplifyInstanceSettings do
  use Ecto.Migration

  # The public URL now comes from the APP_URL environment variable, and the app
  # name was never displayed.
  def change do
    alter table(:instance_settings) do
      remove :app_name, :string, null: false, default: "Blackboex"
      remove :public_url, :string, null: false, default: "http://localhost:4000"
    end
  end
end
