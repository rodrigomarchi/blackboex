defmodule Blackboex.Repo.Migrations.AddPagesToApprovals do
  use Ecto.Migration

  def change do
    alter table(:approvals) do
      add :token, :string
      add :decided_by_name, :string
    end

    create unique_index(:approvals, [:token])
  end
end
