defmodule Blackboex.Tenancy do
  @moduledoc """
  Composable tenant-scoping helpers for `*Queries` modules.

  Replaces the repeated `where([r], r.organization_id == ^id)` /
  `where([r], r.project_id == ^id)` boilerplate spread across the per-context
  query builders, and refuses to build an unscoped query from a tenant-less
  `%Blackboex.Accounts.Scope{}` — a missing tenant raises instead of silently
  returning every row (cross-tenant leak / full-table scan footgun).

  Both helpers accept either a raw `Ecto.UUID` id or a `%Scope{}` that carries
  the relevant tenant. They scope the FIRST binding of the query, so they compose
  before any `join`/`order_by`/`limit`.

      Api |> Tenancy.scope_org(scope) |> order_by(desc: :inserted_at)
      Api |> Tenancy.scope_project(project_id)
  """

  import Ecto.Query, warn: false

  alias Blackboex.Accounts.Scope

  @spec scope_org(Ecto.Queryable.t(), Scope.t() | Ecto.UUID.t()) :: Ecto.Query.t()
  def scope_org(query, %Scope{organization: %{id: organization_id}})
      when is_binary(organization_id) do
    scope_org(query, organization_id)
  end

  def scope_org(_query, %Scope{}) do
    raise ArgumentError, "scope_org/2 requires a scope carrying an organization"
  end

  def scope_org(query, organization_id) when is_binary(organization_id) do
    where(query, [r], r.organization_id == ^organization_id)
  end

  @spec scope_project(Ecto.Queryable.t(), Scope.t() | Ecto.UUID.t()) :: Ecto.Query.t()
  def scope_project(query, %Scope{project: %{id: project_id}}) when is_binary(project_id) do
    scope_project(query, project_id)
  end

  def scope_project(_query, %Scope{}) do
    raise ArgumentError, "scope_project/2 requires a scope carrying a project"
  end

  def scope_project(query, project_id) when is_binary(project_id) do
    where(query, [r], r.project_id == ^project_id)
  end
end
