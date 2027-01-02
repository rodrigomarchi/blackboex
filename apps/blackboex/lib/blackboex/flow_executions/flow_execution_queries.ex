defmodule Blackboex.FlowExecutions.FlowExecutionQueries do
  @moduledoc """
  Composable query builders for the FlowExecution schema.
  """

  import Ecto.Query, warn: false

  alias Blackboex.FlowExecutions.FlowExecution
  alias Blackboex.FlowExecutions.NodeExecution
  alias Blackboex.FlowExecutions.NodeStep
  alias Blackboex.Flows.Flow

  @doc "Executions that did the work of a flow, without the tests."
  @spec runs() :: Ecto.Query.t()
  def runs, do: from(e in FlowExecution, where: e.kind == "run")

  @spec list_for_flow(Ecto.UUID.t()) :: Ecto.Query.t()
  def list_for_flow(flow_id) do
    runs()
    |> where([e], e.flow_id == ^flow_id)
    |> order_by([e], desc: e.inserted_at)
  end

  @doc "The last runs of each flow, with only what a list shows."
  @spec last_runs([Ecto.UUID.t()], pos_integer()) :: Ecto.Query.t()
  def last_runs(flow_ids, count) do
    runs =
      from e in runs(),
        where: e.flow_id == parent_as(:flow).id,
        order_by: [desc: e.inserted_at],
        limit: ^count,
        select: %{id: e.id, flow_id: e.flow_id, status: e.status, inserted_at: e.inserted_at}

    from f in Flow,
      as: :flow,
      where: f.id in ^flow_ids,
      inner_lateral_join: e in subquery(runs),
      on: true,
      order_by: e.inserted_at,
      select: e
  end

  @doc "The runs of a project that failed since a time, the last one first, with their flow."
  @spec failures(Ecto.UUID.t(), DateTime.t()) :: Ecto.Query.t()
  def failures(project_id, since) do
    from e in failed_since(since),
      where: e.project_id == ^project_id,
      order_by: [desc: e.inserted_at],
      preload: :flow
  end

  @doc """
  The runs that failed since a time. A flow that took down the flow that called it is one
  failure, the one of the flow that called.
  """
  @spec failed_since(DateTime.t()) :: Ecto.Query.t()
  def failed_since(since) do
    from e in runs(),
      left_join: parent in assoc(e, :parent_execution),
      where: e.status == "failed" and e.inserted_at >= ^since,
      where: is_nil(parent.id) or parent.status != "failed"
  end

  @doc "One step that waited for a person or an event, of the execution that the query calls `:run`."
  @spec wait_of_run() :: Ecto.Query.t()
  def wait_of_run do
    from n in NodeExecution,
      where: n.flow_execution_id == parent_as(:run).id,
      where:
        not is_nil(n.wait_event_type) or not is_nil(n.wait_until) or
          fragment("cardinality(?) > 0", n.waits_on),
      limit: 1,
      select: %{id: n.id}
  end

  @filters %{
    "completed" => ["completed"],
    "failed" => ["failed"],
    "waiting" => ["halted"],
    "running" => ["pending", "running"]
  }

  @doc "The filters of a history by status, besides `all`, with the statuses of each one."
  @spec filters() :: %{String.t() => [String.t()]}
  def filters, do: @filters

  @spec filtered(Ecto.Query.t(), String.t()) :: Ecto.Query.t()
  def filtered(query, "all"), do: query

  def filtered(query, filter),
    do: where(query, [e], e.status in ^Map.fetch!(@filters, filter))

  @spec page(Ecto.Query.t(), pos_integer(), pos_integer()) :: Ecto.Query.t()
  def page(query, page, size), do: query |> limit(^size) |> offset(^((page - 1) * size))

  @spec count_by_status(Ecto.UUID.t()) :: Ecto.Query.t()
  def count_by_status(flow_id) do
    from e in runs(),
      where: e.flow_id == ^flow_id,
      group_by: e.status,
      select: {e.status, count(e.id)}
  end

  @doc "The last executions that ended and have the result of one of the nodes, or any without nodes."
  @spec with_result_of(Ecto.UUID.t(), [String.t()], pos_integer()) :: Ecto.Query.t()
  def with_result_of(flow_id, node_ids, limit) do
    query =
      from e in list_for_flow(flow_id),
        where: e.status in ["completed", "failed"],
        limit: ^limit

    if node_ids == [] do
      query
    else
      results =
        from n in NodeExecution,
          where: n.node_id in ^node_ids and n.status == "completed",
          select: n.flow_execution_id

      from e in query, where: e.id in subquery(results)
    end
  end

  @doc "The tests of a definition as the fix of an execution, the last one first."
  @spec fix_tests(Ecto.UUID.t(), map()) :: Ecto.Query.t()
  def fix_tests(source_id, definition) do
    from e in FlowExecution,
      where: e.kind == "fix" and e.source_execution_id == ^source_id,
      where: e.definition == ^definition,
      order_by: [desc: e.inserted_at]
  end

  @spec by_id(Ecto.UUID.t()) :: Ecto.Query.t()
  def by_id(id) do
    FlowExecution
    |> where([e], e.id == ^id)
  end

  @spec by_org_and_id(Ecto.UUID.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_org_and_id(org_id, id) do
    FlowExecution
    |> where([e], e.id == ^id and e.organization_id == ^org_id)
  end

  @spec by_flow_and_id(Ecto.UUID.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_flow_and_id(flow_id, id) do
    FlowExecution
    |> where([e], e.flow_id == ^flow_id and e.id == ^id)
  end

  @doc "With its nodes in the order they started."
  @spec with_node_executions(Ecto.Query.t()) :: Ecto.Query.t()
  def with_node_executions(query) do
    steps = from s in NodeStep, order_by: s.position, preload: :approval

    nodes =
      from n in NodeExecution, order_by: n.inserted_at, preload: [:approvals, steps: ^steps]

    preload(query, node_executions: ^nodes)
  end

  @doc "The execution, when it can run and no process is running it."
  @spec claimable(Ecto.UUID.t(), DateTime.t()) :: Ecto.Query.t()
  def claimable(id, now) do
    from e in FlowExecution,
      where: e.id == ^id and e.status in ["pending", "running"],
      where: is_nil(e.lease_until) or e.lease_until < ^now
  end

  @doc "Locks the execution until the transaction ends."
  @spec locked(Ecto.UUID.t()) :: Ecto.Query.t()
  def locked(id), do: from(e in FlowExecution, where: e.id == ^id, lock: "FOR UPDATE")

  @doc """
  Executions whose process died. One that a running parent started is left out: the parent
  continues it.
  """
  @spec interrupted(DateTime.t()) :: Ecto.Query.t()
  def interrupted(now) do
    from e in FlowExecution,
      left_join: p in assoc(e, :parent_execution),
      where: e.status == "running",
      where: is_nil(e.lease_until) or e.lease_until < ^now,
      where: is_nil(p.id) or p.status != "running"
  end

  @doc "Executions that the nodes of an execution started."
  @spec children(Ecto.UUID.t()) :: Ecto.Query.t()
  def children(id), do: from(e in FlowExecution, where: e.parent_execution_id == ^id)

  @doc "The ones with these statuses."
  @spec children(Ecto.UUID.t(), [String.t()]) :: Ecto.Query.t()
  def children(id, statuses) do
    from e in children(id), where: e.status in ^statuses, order_by: e.inserted_at
  end

  @doc "Which executions and flows those are, without their data."
  @spec summaries(Ecto.Queryable.t()) :: Ecto.Query.t()
  def summaries(query) do
    from e in query,
      join: f in assoc(e, :flow),
      order_by: e.inserted_at,
      select: %{
        id: e.id,
        node_id: e.parent_node_id,
        status: e.status,
        flow_id: f.id,
        flow_name: f.name
      }
  end

  @doc "Nodes that wait, chosen by the event they wait for or by their id."
  @spec waiting_nodes(Ecto.UUID.t(), {:event, String.t()} | {:node, String.t()}) :: Ecto.Query.t()
  def waiting_nodes(id, {:event, event_type}),
    do: from(n in waiting_nodes(id), where: n.wait_event_type == ^event_type)

  def waiting_nodes(id, {:node, node_id}),
    do: from(n in waiting_nodes(id), where: n.node_id == ^node_id)

  @doc "What the nodes of these types gave: `{execution_id, output}`."
  @spec outputs([Ecto.UUID.t()], [String.t()]) :: Ecto.Query.t()
  def outputs(ids, types) do
    from n in NodeExecution,
      where: n.flow_execution_id in ^ids and n.node_type in ^types,
      select: {n.flow_execution_id, n.output}
  end

  @doc "What the tools of the AI nodes gave: `{execution_id, result}`."
  @spec tool_results([Ecto.UUID.t()]) :: Ecto.Query.t()
  def tool_results(ids) do
    from s in NodeStep,
      join: n in assoc(s, :node_execution),
      where: n.flow_execution_id in ^ids and s.kind == "tool",
      select: {n.flow_execution_id, s.result}
  end

  @spec steps(Ecto.UUID.t()) :: Ecto.Query.t()
  def steps(node_execution_id) do
    from s in NodeStep,
      where: s.node_execution_id == ^node_execution_id,
      order_by: s.position
  end

  @doc "Nodes of the execution that wait for a decision or for another flow."
  @spec waits(Ecto.UUID.t(), [String.t()]) :: Ecto.Query.t()
  def waits(id, node_ids) do
    from n in NodeExecution,
      where: n.flow_execution_id == ^id and n.node_id in ^node_ids and n.status == "halted",
      select: n.waits_on
  end

  # A sub-flow node also waits, but only the execution it started can receive the event
  defp waiting_nodes(id) do
    from n in NodeExecution,
      where: n.flow_execution_id == ^id and n.status == "halted",
      where: n.node_type == "webhook_wait"
  end
end
