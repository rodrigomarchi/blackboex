defmodule Blackboex.Repo.Migrations.DropLegacyApiEditProposals do
  use Ecto.Migration

  def up do
    drop_if_exists table(:api_edit_proposals)
  end

  def down do
    :ok
  end
end
