defmodule Blackboex.LLM.Integrations.IntegrationQueries do
  @moduledoc "Query builders for the LLM integrations of a project."

  import Ecto.Query, warn: false

  alias Blackboex.LLM.Integrations.Integration

  @spec for_project(Ecto.UUID.t()) :: Ecto.Query.t()
  def for_project(project_id) do
    from i in Integration, where: i.project_id == ^project_id
  end

  @spec ordered(Ecto.Queryable.t()) :: Ecto.Query.t()
  def ordered(query), do: from(i in query, order_by: i.name)

  @spec by_id(Ecto.UUID.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_id(project_id, id) do
    from i in for_project(project_id), where: i.id == ^id
  end

  @spec active(Ecto.UUID.t()) :: Ecto.Query.t()
  def active(project_id) do
    from i in for_project(project_id), where: i.active
  end
end
