defmodule Blackboex.Repo.Migrations.PagesHaveTheParentInTheSameProject do
  use Ecto.Migration

  def up do
    create unique_index(:pages, [:id, :project_id])
    drop constraint(:pages, :pages_parent_id_fkey)

    alter table(:pages) do
      modify :parent_id,
             references(:pages,
               type: :binary_id,
               with: [project_id: :project_id],
               on_delete: {:nilify, [:parent_id]}
             )
    end

    drop index(:pages, [:parent_id, :position])
    create index(:pages, [:parent_id, :project_id])
  end
end
