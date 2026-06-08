defmodule Blackboex.Repo.Migrations.AddCompositeTenantFkToApis do
  use Ecto.Migration

  # Tenancy invariant: an api's organization_id must equal its project's
  # organization_id. The app guards this via `Apis.ensure_project_in_org/2`, but
  # raw inserts (admin panel, `bin/blackboex eval`) bypass that. Enforce it at the
  # DB level with a composite FK `(project_id, organization_id) ->
  # projects(id, organization_id)`.
  #
  # The composite FK requires a UNIQUE constraint on exactly `(id,
  # organization_id)` in `projects` (the PK on `id` alone is not enough).

  def up do
    create unique_index(:projects, [:id, :organization_id])

    drop constraint(:apis, "apis_project_id_fkey")

    alter table(:apis) do
      modify :project_id,
             references(:projects,
               with: [organization_id: :organization_id],
               match: :full,
               type: :binary_id,
               on_delete: :delete_all
             ),
             null: false
    end

    # Supporting leading index for the composite FK (enforced by
    # Blackboex.Repo.IndexCoverageTest). Supersedes the plain `(project_id)`
    # index for FK lookups while still serving project_id-prefixed queries.
    create index(:apis, [:project_id, :organization_id])
  end

  def down do
    drop index(:apis, [:project_id, :organization_id])

    drop constraint(:apis, "apis_project_id_fkey")

    alter table(:apis) do
      modify :project_id, references(:projects, type: :binary_id, on_delete: :delete_all),
        null: false
    end

    drop unique_index(:projects, [:id, :organization_id])
  end
end
