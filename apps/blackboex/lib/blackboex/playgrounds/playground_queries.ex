defmodule Blackboex.Playgrounds.PlaygroundQueries do
  @moduledoc """
  Composable query builders for the Playground schema.
  """

  import Ecto.Query, warn: false

  alias Blackboex.Playgrounds.Playground

  @spec list_for_project(Ecto.UUID.t()) :: Ecto.Query.t()
  def list_for_project(project_id) do
    Playground
    |> where([p], p.project_id == ^project_id)
    |> order_by([p], asc: p.name)
  end

  @spec by_project_and_id(Ecto.UUID.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_project_and_id(project_id, playground_id) do
    Playground
    |> where([p], p.project_id == ^project_id and p.id == ^playground_id)
  end

  @spec by_org_and_id(Ecto.UUID.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_org_and_id(org_id, playground_id) do
    Playground
    |> where([p], p.organization_id == ^org_id and p.id == ^playground_id)
  end

  @spec by_project_and_slug(Ecto.UUID.t(), String.t()) :: Ecto.Query.t()
  def by_project_and_slug(project_id, slug) do
    Playground
    |> where([p], p.project_id == ^project_id and p.slug == ^slug)
  end
end
