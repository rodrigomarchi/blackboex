defmodule Blackboex.Repo.Migrations.AddCompositeTenantFkToFlowsPagesPlaygrounds do
  use Ecto.Migration

  # Extend the tenancy backstop (see AddCompositeTenantFkToApis) to the remaining
  # project-scoped resources: a resource's organization_id must equal its
  # project's organization_id. Enforced with a composite FK
  # `(project_id, organization_id) -> projects(id, organization_id)`.
  #
  # The `projects (id, organization_id)` unique index already exists (added with
  # the apis FK). Each table keeps its current `on_delete: :delete_all` and gains
  # a supporting leading index on `(project_id, organization_id)` for
  # Blackboex.Repo.IndexCoverageTest.

  @tables [:flows, :pages, :playgrounds]

  def up do
    for table <- @tables do
      drop constraint(table, "#{table}_project_id_fkey")

      alter table(table) do
        modify :project_id,
               references(:projects,
                 with: [organization_id: :organization_id],
                 match: :full,
                 type: :binary_id,
                 on_delete: :delete_all
               ),
               null: false
      end

      create index(table, [:project_id, :organization_id])
    end
  end

  def down do
    for table <- @tables do
      drop index(table, [:project_id, :organization_id])

      drop constraint(table, "#{table}_project_id_fkey")

      alter table(table) do
        modify :project_id, references(:projects, type: :binary_id, on_delete: :delete_all),
          null: false
      end
    end
  end
end
