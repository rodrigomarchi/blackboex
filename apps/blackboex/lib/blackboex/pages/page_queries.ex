defmodule Blackboex.Pages.PageQueries do
  @moduledoc """
  Composable query builders for the Page schema.
  """

  import Ecto.Query, warn: false

  alias Blackboex.Pages.Page

  @spec by_project_and_id(Ecto.UUID.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_project_and_id(project_id, page_id) do
    Page
    |> where([p], p.project_id == ^project_id and p.id == ^page_id)
  end

  @spec by_org_and_id(Ecto.UUID.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_org_and_id(org_id, page_id) do
    Page
    |> where([p], p.organization_id == ^org_id and p.id == ^page_id)
  end

  @spec by_project_and_slug(Ecto.UUID.t(), String.t()) :: Ecto.Query.t()
  def by_project_and_slug(project_id, slug) do
    Page
    |> where([p], p.project_id == ^project_id and p.slug == ^slug)
  end

  @spec tree_for_project(Ecto.UUID.t()) :: Ecto.Query.t()
  def tree_for_project(project_id) do
    Page
    |> where([p], p.project_id == ^project_id)
    |> order_by([p], asc: p.position, asc: p.inserted_at)
  end

  @doc "The pages inside another one, in their order. With `nil`, the ones of the top."
  @spec children_of(Ecto.UUID.t(), Ecto.UUID.t() | nil) :: Ecto.Query.t()
  def children_of(project_id, nil),
    do: project_id |> tree_for_project() |> where([p], is_nil(p.parent_id))

  def children_of(project_id, parent_id),
    do: project_id |> tree_for_project() |> where([p], p.parent_id == ^parent_id)

  @spec by_id(Ecto.UUID.t()) :: Ecto.Query.t()
  def by_id(page_id), do: where(Page, [p], p.id == ^page_id)

  @spec max_position(Ecto.UUID.t(), Ecto.UUID.t() | nil) :: Ecto.Query.t()
  def max_position(project_id, nil) do
    Page
    |> where([p], p.project_id == ^project_id and is_nil(p.parent_id))
    |> select([p], max(p.position))
  end

  def max_position(project_id, parent_id) do
    Page
    |> where([p], p.project_id == ^project_id and p.parent_id == ^parent_id)
    |> select([p], max(p.position))
  end

  @doc """
  Returns a single page by id, selecting only id and parent_id.
  Used for walking the ancestor chain iteratively.
  """
  @spec parent_lookup(Ecto.UUID.t()) :: Ecto.Query.t()
  def parent_lookup(page_id) do
    Page
    |> where([p], p.id == ^page_id)
    |> select([p], {p.id, p.parent_id})
  end
end
