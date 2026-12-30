defmodule Blackboex.Flows.FlowQueries do
  @moduledoc """
  Composable query builders for the Flow schema.

  Tenant filters go through `Blackboex.Tenancy.scope_org/2` /
  `scope_project/2` rather than open-coded `where` clauses.
  """

  import Ecto.Query, warn: false

  alias Blackboex.Flows.Flow
  alias Blackboex.Tenancy

  @spec by_org_and_id(Ecto.UUID.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_org_and_id(organization_id, flow_id) do
    Flow
    |> Tenancy.scope_org(organization_id)
    |> where([f], f.id == ^flow_id)
  end

  @spec list_for_project(Ecto.UUID.t()) :: Ecto.Query.t()
  def list_for_project(project_id) do
    Flow
    |> Tenancy.scope_project(project_id)
    |> order_by([f], asc: f.name)
  end

  @spec by_project_and_id(Ecto.UUID.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_project_and_id(project_id, flow_id) do
    Flow
    |> Tenancy.scope_project(project_id)
    |> where([f], f.id == ^flow_id)
  end

  @spec by_project_and_slug(Ecto.UUID.t(), String.t()) :: Ecto.Query.t()
  def by_project_and_slug(project_id, slug) do
    Flow
    |> Tenancy.scope_project(project_id)
    |> where([f], f.slug == ^slug)
  end

  @spec by_org_project_and_slug(Ecto.UUID.t(), Ecto.UUID.t(), String.t()) :: Ecto.Query.t()
  def by_org_project_and_slug(organization_id, project_id, slug) do
    Flow
    |> Tenancy.scope_org(organization_id)
    |> Tenancy.scope_project(project_id)
    |> where([f], f.slug == ^slug)
  end
end
