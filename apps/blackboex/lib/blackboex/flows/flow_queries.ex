defmodule Blackboex.Flows.FlowQueries do
  @moduledoc """
  Composable query builders for the Flow schema.

  Tenant filters go through `Blackboex.Tenancy.scope_org/2` /
  `scope_project/2` rather than open-coded `where` clauses.
  """

  import Ecto.Query, warn: false

  alias Blackboex.Flows.Flow
  alias Blackboex.Tenancy

  @spec list_for_org(Ecto.UUID.t()) :: Ecto.Query.t()
  def list_for_org(organization_id) do
    Flow
    |> Tenancy.scope_org(organization_id)
    |> order_by([f], desc: f.inserted_at)
  end

  @spec by_org_and_id(Ecto.UUID.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_org_and_id(organization_id, flow_id) do
    Flow
    |> Tenancy.scope_org(organization_id)
    |> where([f], f.id == ^flow_id)
  end

  @spec by_org_and_slug(Ecto.UUID.t(), String.t()) :: Ecto.Query.t()
  def by_org_and_slug(organization_id, slug) do
    Flow
    |> Tenancy.scope_org(organization_id)
    |> where([f], f.slug == ^slug)
  end

  @spec search(Ecto.Query.t(), String.t()) :: Ecto.Query.t()
  def search(query, term) do
    like = "%#{term}%"
    where(query, [f], ilike(f.name, ^like) or ilike(f.description, ^like))
  end

  @spec list_for_project(Ecto.UUID.t()) :: Ecto.Query.t()
  def list_for_project(project_id) do
    Flow
    |> Tenancy.scope_project(project_id)
    |> order_by([f], desc: f.inserted_at)
  end

  @doc """
  Returns flows for a project ordered by name ASC, with an optional `:limit` (default 50).
  """
  @spec list_for_project_sorted(Ecto.UUID.t(), keyword()) :: Ecto.Query.t()
  def list_for_project_sorted(project_id, opts \\ []) do
    limit = Keyword.get(opts, :limit, 50)

    Flow
    |> Tenancy.scope_project(project_id)
    |> order_by([f], asc: f.name)
    |> limit(^limit)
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

  @spec by_org_and_id_only(Ecto.UUID.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_org_and_id_only(org_id, flow_id) do
    Flow
    |> Tenancy.scope_org(org_id)
    |> where([f], f.id == ^flow_id)
  end
end
