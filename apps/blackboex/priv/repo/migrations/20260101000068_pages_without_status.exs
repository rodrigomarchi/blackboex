defmodule Blackboex.Repo.Migrations.PagesWithoutStatus do
  use Ecto.Migration

  # Nothing ever read it
  def change do
    drop constraint(:pages, :pages_status_check, check: "status IN ('draft','published')")

    alter table(:pages) do
      remove :status, :string, null: false, default: "draft"
    end
  end
end
