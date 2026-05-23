defmodule Blackboex.Repo.Migrations.RemoveWebhookTokenFromFlows do
  use Ecto.Migration

  def change do
    drop_if_exists unique_index(:flows, [:webhook_token])

    alter table(:flows) do
      remove_if_exists :webhook_token, :string
    end
  end
end
