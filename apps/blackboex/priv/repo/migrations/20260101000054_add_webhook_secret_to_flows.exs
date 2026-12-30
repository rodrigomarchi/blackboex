defmodule Blackboex.Repo.Migrations.AddWebhookSecretToFlows do
  use Ecto.Migration

  def change do
    alter table(:flows) do
      add :webhook_secret, :binary, null: false
    end
  end
end
