defmodule Blackboex.Apis.ApiQueries do
  @moduledoc """
  Composable query builders for the Api schema.

  Tenant filters go through `Blackboex.Tenancy.scope_org/2` /
  `scope_project/2` rather than open-coded `where` clauses.
  """

  import Ecto.Query, warn: false

  alias Blackboex.Apis.Api
  alias Blackboex.Tenancy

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
    |> order_by([a], asc: a.name)
  end

  @spec by_project_and_id(Ecto.UUID.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_project_and_id(project_id, api_id) do
    Api
    |> Tenancy.scope_project(project_id)
    |> where([a], a.id == ^api_id)
  end

  @spec by_project_and_slug(Ecto.UUID.t(), String.t()) :: Ecto.Query.t()
  def by_project_and_slug(project_id, slug) do
    Api
    |> Tenancy.scope_project(project_id)
    |> where([a], a.slug == ^slug)
  end

  @doc "The API of an address, with its organization and its project."
  @spec by_path(String.t(), String.t(), String.t()) :: Ecto.Query.t()
  def by_path(org_slug, project_slug, api_slug) do
    from a in Api,
      join: o in assoc(a, :organization),
      join: p in assoc(a, :project),
      where: o.slug == ^org_slug and p.slug == ^project_slug and a.slug == ^api_slug,
      preload: [organization: o, project: p]
  end

  @spec callable(Ecto.Query.t()) :: Ecto.Query.t()
  def callable(query), do: where(query, [a], a.status in ["compiled", "published"])

  @spec public(Ecto.Query.t()) :: Ecto.Query.t()
  def public(query), do: where(query, [a], a.status == "published" and a.visibility == "public")
end
