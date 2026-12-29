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

  @doc """
  The API that a path calls: `[org_slug, project_slug, api_slug]`, or `[org_slug, api_slug]`.
  The short path can match more than one project: a published API comes first, then the oldest.
  """
  @spec by_path([String.t()]) :: Ecto.Query.t()
  def by_path([org_slug, project_slug, api_slug]) do
    from [project: p] in by_path([org_slug, api_slug]), where: p.slug == ^project_slug
  end

  def by_path([org_slug, api_slug]) do
    from a in Api,
      join: o in assoc(a, :organization),
      join: p in assoc(a, :project),
      as: :project,
      where: o.slug == ^org_slug and a.slug == ^api_slug,
      order_by: [desc: a.status == "published", asc: a.inserted_at],
      limit: 1,
      preload: [organization: o, project: p]
  end

  @spec callable(Ecto.Query.t()) :: Ecto.Query.t()
  def callable(query), do: where(query, [a], a.status in ["compiled", "published"])

  @spec public(Ecto.Query.t()) :: Ecto.Query.t()
  def public(query), do: where(query, [a], a.status == "published" and a.visibility == "public")
end
