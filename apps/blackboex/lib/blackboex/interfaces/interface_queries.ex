defmodule Blackboex.Interfaces.InterfaceQueries do
  @moduledoc "Query builders of `Blackboex.Interfaces`."

  import Ecto.Query

  alias Blackboex.FlowExecutions.FlowExecution
  alias Blackboex.Interfaces.Interface

  @doc "With their flow, newest first."
  @spec for_project(Ecto.UUID.t(), String.t()) :: Ecto.Query.t()
  def for_project(project_id, kind),
    do: where(with_flow([kind]), [_i, f], f.project_id == ^project_id)

  @spec for_flow(Ecto.UUID.t(), String.t()) :: Ecto.Query.t()
  def for_flow(flow_id, kind), do: where(with_flow([kind]), [_i, f], f.id == ^flow_id)

  @spec by_id(Ecto.Query.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_id(query, id), do: where(query, [i], i.id == ^id)

  @doc "With its flow, project and organization."
  @spec by_token(String.t(), [String.t()]) :: Ecto.Query.t()
  def by_token(token, kinds) do
    from [i, f] in with_flow(kinds),
      where: i.token == ^token,
      preload: [flow: {f, [:project, :organization]}]
  end

  @doc "Nothing else changes it, or starts its flow, until the transaction ends."
  @spec locked(Ecto.UUID.t()) :: Ecto.Query.t()
  def locked(id), do: from(i in Interface, where: i.id == ^id, lock: "FOR UPDATE")

  @doc "The times it started the flow, newest first."
  @spec executions(Ecto.UUID.t()) :: Ecto.Query.t()
  def executions(interface_id) do
    from e in FlowExecution,
      where: e.interface_id == ^interface_id,
      order_by: [desc: e.inserted_at, desc: e.id]
  end

  @spec since(Ecto.Query.t(), DateTime.t()) :: Ecto.Query.t()
  def since(query, time), do: where(query, [e], e.inserted_at >= ^time)

  @spec page(Ecto.Query.t(), pos_integer(), non_neg_integer()) :: Ecto.Query.t()
  def page(query, limit, offset), do: query |> limit(^limit) |> offset(^offset)

  # ── Conversations of a chat ──────────────────────────────────

  @spec in_conversation(Ecto.Query.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def in_conversation(query, id), do: where(query, [e], e.conversation_id == ^id)

  @doc "One line for each conversation: how it started and how it is. The last to change first."
  @spec conversations(Ecto.UUID.t()) :: Ecto.Query.t()
  def conversations(interface_id) do
    from e in FlowExecution,
      where: e.interface_id == ^interface_id and not is_nil(e.conversation_id),
      group_by: e.conversation_id,
      order_by: [desc: max(e.inserted_at), desc: e.conversation_id],
      select: %{
        id: e.conversation_id,
        message: fragment("(array_agg(?->>'message' ORDER BY ?))[1]", e.input, e.inserted_at),
        from: fragment("(array_agg(?->>'submitted_by' ORDER BY ?))[1]", e.input, e.inserted_at),
        status: fragment("(array_agg(? ORDER BY ? DESC))[1]", e.status, e.inserted_at),
        turns: count(e.id),
        last_at: type(max(e.inserted_at), :utc_datetime_usec)
      }
  end

  @spec conversation_count(Ecto.UUID.t()) :: Ecto.Query.t()
  def conversation_count(interface_id) do
    from e in FlowExecution,
      where: e.interface_id == ^interface_id,
      select: count(e.conversation_id, :distinct)
  end

  # ── How much they are used ───────────────────────────────────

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

  defp with_flow(kinds) do
    from i in Interface,
      join: f in assoc(i, :flow),
      where: i.kind in ^kinds,
      preload: [flow: f],
      order_by: [desc: i.inserted_at, desc: i.id]
  end
end
