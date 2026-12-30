defmodule Blackboex.Approvals.ApprovalQueries do
  @moduledoc "Composable query builders for the Approval schema."

  import Ecto.Query

  alias Blackboex.Approvals.Approval

  @spec for_project(Ecto.UUID.t()) :: Ecto.Query.t()
  def for_project(project_id) do
    from a in Approval,
      where: a.project_id == ^project_id,
      preload: [:decided_by, :node_step, flow_execution: :flow]
  end

  @spec pending(Ecto.Queryable.t()) :: Ecto.Query.t()
  def pending(query \\ Approval), do: from(a in query, where: a.status == "pending")

  @spec oldest_first(Ecto.Queryable.t()) :: Ecto.Query.t()
  def oldest_first(query), do: from(a in query, order_by: [a.inserted_at, a.id])

  @doc "The ones a person decided or that expired, newest first."
  @spec closed(Ecto.Queryable.t(), pos_integer()) :: Ecto.Query.t()
  def closed(query, limit) do
    from a in query,
      where: a.status in ["approved", "rejected", "expired"],
      order_by: [desc: a.decided_at, desc: a.id],
      limit: ^limit
  end

  @spec for_execution(Ecto.UUID.t()) :: Ecto.Query.t()
  def for_execution(execution_id),
    do: from(a in Approval, where: a.flow_execution_id == ^execution_id)

  @doc "What a node asked, or one of its steps."
  @spec for_node(Ecto.UUID.t(), Ecto.UUID.t() | nil) :: Ecto.Query.t()
  def for_node(node_execution_id, nil) do
    from a in Approval,
      where: a.node_execution_id == ^node_execution_id and is_nil(a.node_step_id),
      preload: :decided_by
  end

  def for_node(node_execution_id, step_id) do
    from a in Approval,
      where: a.node_execution_id == ^node_execution_id and a.node_step_id == ^step_id,
      preload: :decided_by
  end

  @doc "The one of a page, with the organization that asks."
  @spec by_token(String.t()) :: Ecto.Query.t()
  def by_token(token) do
    from a in Approval,
      where: a.token == ^token,
      preload: [:decided_by, :organization]
  end

  @doc "The pending ones whose time did not end."
  @spec open(DateTime.t()) :: Ecto.Query.t()
  def open(now),
    do: from(a in pending(), where: is_nil(a.expires_at) or a.expires_at > ^now)

  @spec expired(DateTime.t()) :: Ecto.Query.t()
  def expired(now), do: from(a in pending(), where: a.expires_at <= ^now)

  @doc "The ones of the list that are no longer pending."
  @spec decided([Ecto.UUID.t()]) :: Ecto.Query.t()
  def decided(ids), do: from(a in Approval, where: a.id in ^ids and a.status != "pending")

  @spec by_id(Ecto.Queryable.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_id(query, id), do: from(a in query, where: a.id == ^id)
end
