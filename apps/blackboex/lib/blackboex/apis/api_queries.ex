defmodule Blackboex.Apis.ApiQueries do
  @moduledoc """
  Composable query builders for the Api schema.

  Tenant filters go through `Blackboex.Tenancy.scope_org/2` /
  `scope_project/2` rather than open-coded `where` clauses.
  """

  import Ecto.Query, warn: false

  alias Blackboex.Apis.Api
  alias Blackboex.Tenancy

  @spec list_for_org(Ecto.UUID.t()) :: Ecto.Query.t()
  def list_for_org(organization_id) do
    Api
    |> Tenancy.scope_org(organization_id)
    |> order_by([a], desc: a.inserted_at)
  end

  @spec by_org_and_id(Ecto.UUID.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_org_and_id(organization_id, api_id) do
    Api
    |> Tenancy.scope_org(organization_id)
    |> where([a], a.id == ^api_id)
  end

  @spec list_for_project(Ecto.UUID.t()) :: Ecto.Query.t()
  def list_for_project(project_id) do
    Api
    |> Tenancy.scope_project(project_id)
    |> order_by([a], desc: a.inserted_at)
  end

  @doc """
  Returns apis for a project ordered by name ASC, with an optional `:limit` (default 50).
  """
  @spec list_for_project_sorted(Ecto.UUID.t(), keyword()) :: Ecto.Query.t()
  def list_for_project_sorted(project_id, opts \\ []) do
    limit = Keyword.get(opts, :limit, 50)

    Api
    |> Tenancy.scope_project(project_id)
    |> order_by([a], asc: a.name)
    |> limit(^limit)
  end

  @spec by_project_and_slug(Ecto.UUID.t(), String.t()) :: Ecto.Query.t()
  def by_project_and_slug(project_id, slug) do
    Api
    |> Tenancy.scope_project(project_id)
    |> where([a], a.slug == ^slug)
  end

  @spec by_org_and_id_only(Ecto.UUID.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_org_and_id_only(org_id, api_id) do
    Api
    |> Tenancy.scope_org(org_id)
    |> where([a], a.id == ^api_id)
  end
end
