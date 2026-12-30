defmodule Blackboex.Interfaces.InterfaceQueries do
  @moduledoc "Query builders of `Blackboex.Interfaces`."

  import Ecto.Query

  alias Blackboex.FlowExecutions.FlowExecution
  alias Blackboex.Interfaces.Interface

  @doc "With their flow, newest first."
  @spec for_project(Ecto.UUID.t(), String.t()) :: Ecto.Query.t()
  def for_project(project_id, kind),
    do: where(with_flow(kind), [_i, f], f.project_id == ^project_id)

  @spec for_flow(Ecto.UUID.t(), String.t()) :: Ecto.Query.t()
  def for_flow(flow_id, kind), do: where(with_flow(kind), [_i, f], f.id == ^flow_id)

  @spec by_id(Ecto.Query.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_id(query, id), do: where(query, [i], i.id == ^id)

  @doc "With its flow, project and organization."
  @spec by_token(String.t(), String.t()) :: Ecto.Query.t()
  def by_token(token, kind) do
    from [i, f] in with_flow(kind),
      where: i.token == ^token,
      preload: [flow: {f, [:project, :organization]}]
  end

  @doc "The times it started the flow, newest first."
  @spec executions(Ecto.UUID.t()) :: Ecto.Query.t()
  def executions(interface_id) do
    from e in FlowExecution,
      where: e.interface_id == ^interface_id,
      order_by: [desc: e.inserted_at, desc: e.id]
  end

  @spec since(Ecto.Query.t(), DateTime.t()) :: Ecto.Query.t()
  def since(query, time), do: where(query, [e], e.inserted_at >= ^time)

  @doc "`{interface_id, day, count}` since a time."
  @spec daily_counts([Ecto.UUID.t()], DateTime.t()) :: Ecto.Query.t()
  def daily_counts(ids, since) do
    from e in FlowExecution,
      where: e.interface_id in ^ids and e.inserted_at >= ^since,
      group_by: [e.interface_id, fragment("?::date", e.inserted_at)],
      select: {e.interface_id, fragment("?::date", e.inserted_at), count(e.id)}
  end

  @doc "`{interface_id, count}`."
  @spec counts([Ecto.UUID.t()]) :: Ecto.Query.t()
  def counts(ids) do
    from e in FlowExecution,
      where: e.interface_id in ^ids,
      group_by: e.interface_id,
      select: {e.interface_id, count(e.id)}
  end

  defp with_flow(kind) do
    from i in Interface,
      join: f in assoc(i, :flow),
      where: i.kind == ^kind,
      preload: [flow: f],
      order_by: [desc: i.inserted_at, desc: i.id]
  end
end
