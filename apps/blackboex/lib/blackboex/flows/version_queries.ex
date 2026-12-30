defmodule Blackboex.Flows.VersionQueries do
  @moduledoc "Query builders for the versions of a flow."

  import Ecto.Query

  alias Blackboex.Flows.FlowVersion

  @spec for_flow(Ecto.UUID.t()) :: Ecto.Query.t()
  def for_flow(flow_id) do
    from v in FlowVersion,
      where: v.flow_id == ^flow_id,
      order_by: [desc: v.number],
      preload: :created_by
  end

  @spec by_number(Ecto.UUID.t(), pos_integer()) :: Ecto.Query.t()
  def by_number(flow_id, number),
    do: from(v in FlowVersion, where: v.flow_id == ^flow_id and v.number == ^number)

  @spec last_number(Ecto.UUID.t()) :: Ecto.Query.t()
  def last_number(flow_id),
    do: from(v in FlowVersion, where: v.flow_id == ^flow_id, select: max(v.number))

  @doc "The number of the last version with this definition."
  @spec number_of(Ecto.UUID.t(), map()) :: Ecto.Query.t()
  def number_of(flow_id, definition) do
    from v in FlowVersion,
      where: v.flow_id == ^flow_id and v.definition == ^definition,
      select: max(v.number)
  end
end
