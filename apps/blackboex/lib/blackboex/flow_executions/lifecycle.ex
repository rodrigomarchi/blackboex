defmodule Blackboex.FlowExecutions.Lifecycle do
  @moduledoc """
  Who runs an execution, and how it waits, continues and ends.

  A process must `claim/1` an execution before it runs it, and renews that lease while it
  works. When the process dies (a deploy, a crash) the lease expires, `list_interrupted/0`
  finds the execution and another process continues from the nodes already saved.

  Every change between `running` and `halted` locks the row, so an event that arrives while
  the execution is stopping is never lost. An execution is always locked before its parent.
  """

  import Ecto.Query, only: [from: 2]

  alias Blackboex.Approvals
  alias Blackboex.Approvals.ApprovalQueries
  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutions.FlowExecution
  alias Blackboex.FlowExecutions.FlowExecutionQueries
  alias Blackboex.FlowExecutions.NodeExecution
  alias Blackboex.Flows.Flow
  alias Blackboex.Repo

  @lease_seconds 60
  @open ["pending", "running", "halted"]

  @doc "Takes an execution to run it. Only one process at a time gets it."
  @spec claim(Ecto.UUID.t()) :: {:ok, FlowExecution.t()} | :busy
  def claim(id) do
    now = DateTime.utc_now()

    query =
      from e in FlowExecutionQueries.claimable(id, now),
        select: e,
        update: [
          set: [
            status: "running",
            started_at: coalesce(e.started_at, ^now),
            lease_until: ^lease(now),
            recoveries:
              fragment("? + (CASE WHEN ? IS NULL THEN 0 ELSE 1 END)", e.recoveries, e.lease_until)
          ]
        ]

    case Repo.update_all(query, []) do
      {1, [execution]} -> {:ok, execution}
      {0, _none} -> :busy
    end
  end

  @spec renew_lease(Ecto.UUID.t()) :: :ok
  def renew_lease(id) do
    Repo.update_all(
      from(e in FlowExecution, where: e.id == ^id and e.status == "running"),
      set: [lease_until: lease(DateTime.utc_now())]
    )

    :ok
  end

  @doc "Loads what a run needs: the definition it started with and the nodes already saved."
  @spec load_plan(FlowExecution.t()) :: FlowExecution.t()
  def load_plan(%FlowExecution{id: id} = execution) do
    plan =
      Repo.one!(
        from e in FlowExecution, where: e.id == ^id, select: map(e, [:definition, :answers])
      )

    execution |> Map.merge(plan) |> Repo.preload([:flow, :node_executions], force: true)
  end

  @doc "The flow as it was when the execution started."
  @spec definition(Ecto.UUID.t()) :: map() | nil
  def definition(id),
    do: Repo.one!(from e in FlowExecution, where: e.id == ^id, select: e.definition)

  @doc "How many executions are above this one, and the form or the chat where the first one began."
  @spec origin(FlowExecution.t()) :: %{
          depth: non_neg_integer(),
          interface_id: Ecto.UUID.t() | nil
        }
  def origin(%FlowExecution{parent_execution_id: nil} = execution),
    do: %{depth: 0, interface_id: execution.interface_id}

  def origin(%FlowExecution{parent_execution_id: parent_id}) do
    above = FlowExecution |> Repo.get!(parent_id) |> origin()
    %{above | depth: above.depth + 1}
  end

  @doc """
  Stops an execution whose `node_ids` wait. Returns `:continue` when one of them got its answer
  while the other nodes were running.
  """
  @spec halt(Ecto.UUID.t(), [String.t()]) :: :halted | :continue
  def halt(id, node_ids) do
    {:ok, status} =
      Repo.transact(fn ->
        execution = Repo.one!(FlowExecutionQueries.locked(id))

        if answered?(id, node_ids) do
          {:ok, :continue}
        else
          event_type = first_event_type(id)
          update!(execution, status: "halted", lease_until: nil, wait_event_type: event_type)
          announce_wait(execution.parent_execution_id, event_type)
          {:ok, :halted}
        end
      end)

    status
  end

  @doc """
  Gives `payload` to the nodes that wait for an event (or to one node), and lets the execution
  run again. The payload is saved first, so it is not lost if the process dies.
  """
  @spec resume(Ecto.UUID.t(), {:event, String.t()} | {:node, String.t()}, map()) ::
          :ok | {:error, :not_waiting}
  def resume(id, match, payload) do
    Repo.transact(fn ->
      with %FlowExecution{status: status} = execution when status in ["running", "halted"] <-
             Repo.one(FlowExecutionQueries.locked(id)),
           [_ | _] = nodes <- Repo.all(FlowExecutionQueries.waiting_nodes(id, match)) do
        Enum.each(nodes, &answer(&1, payload))
        {:ok, wake(execution)}
      else
        _not_waiting -> {:error, :not_waiting}
      end
    end)
    |> case do
      {:ok, _execution} -> :ok
      error -> error
    end
  end

  @doc """
  Runs `fun`, which saves what a node waits for, and lets the execution run again. Both happen
  or none.
  """
  @spec answer_wait(Ecto.UUID.t(), (-> {:ok, result} | {:error, reason})) ::
          {:ok, result} | {:error, reason}
        when result: term(), reason: term()
  def answer_wait(id, fun) do
    Repo.transact(fn ->
      execution = Repo.one!(FlowExecutionQueries.locked(id))

      with {:ok, result} <- fun.() do
        wake(execution)
        {:ok, result}
      end
    end)
  end

  @doc """
  Ends a running execution with `fun` and wakes the parent that waits for it. Returns the
  parent, when it has to run again.
  """
  @spec finish(Ecto.UUID.t(), (FlowExecution.t() ->
                                 {:ok, FlowExecution.t()} | {:error, Ecto.Changeset.t()})) ::
          FlowExecution.t() | nil
  def finish(id, fun) do
    {:ok, parent} =
      Repo.transact(fn ->
        case Repo.one(FlowExecutionQueries.locked(id)) do
          %FlowExecution{status: "running"} = execution ->
            {:ok, _ended} = fun.(execution)
            {:ok, wake_parent(execution)}

          # Something cancelled it while it ran
          _ended ->
            {:ok, nil}
        end
      end)

    parent
  end

  @doc "Fails an execution that did not end, and the ones it started."
  @spec cancel(Ecto.UUID.t(), String.t()) :: :ok
  def cancel(id, reason) do
    changes = [status: "failed", error: reason, finished_at: DateTime.utc_now()]

    query =
      from e in FlowExecution,
        where: e.id == ^id and e.status in @open,
        select: e.project_id

    {:ok, projects} =
      Repo.transact(fn ->
        {_count, projects} = Repo.update_all(query, set: changes)
        Approvals.cancel(id)
        {:ok, projects}
      end)

    Enum.each(projects, &Approvals.broadcast/1)
    cancel_children(id, reason)
  end

  @spec cancel_children(Ecto.UUID.t(), String.t()) :: :ok
  def cancel_children(id, reason) do
    id |> FlowExecutionQueries.children(@open) |> Repo.all() |> Enum.each(&cancel(&1.id, reason))
  end

  @doc "The execution that a sub-flow node started. Creates it the first time."
  @spec child(Flow.t(), term(), Ecto.UUID.t(), String.t()) :: FlowExecution.t()
  def child(flow, input, parent_id, node_id) do
    with nil <-
           Repo.get_by(FlowExecution, parent_execution_id: parent_id, parent_node_id: node_id) do
      parent = %{parent_execution_id: parent_id, parent_node_id: node_id}
      {:ok, child} = FlowExecutions.create_execution(flow, input, parent)
      child
    end
  end

  @spec waiting_children(Ecto.UUID.t()) :: [FlowExecution.t()]
  def waiting_children(id),
    do: id |> FlowExecutionQueries.children(["running", "halted"]) |> Repo.all()

  @doc "Executions that must continue because the process that ran them died."
  @spec list_interrupted() :: [FlowExecution.t()]
  def list_interrupted, do: DateTime.utc_now() |> FlowExecutionQueries.interrupted() |> Repo.all()

  # ── Private ──────────────────────────────────────────────────

  defp lease(now), do: DateTime.add(now, @lease_seconds, :second)

  defp answered?(id, node_ids) do
    waits = id |> FlowExecutionQueries.waits(node_ids) |> Repo.all()
    waits_on = List.flatten(waits)

    length(waits) < length(node_ids) or
      Repo.exists?(ApprovalQueries.decided(waits_on)) or
      Repo.exists?(
        from e in FlowExecution, where: e.id in ^waits_on and e.status in ["completed", "failed"]
      )
  end

  defp first_event_type(id) do
    Repo.one(
      from n in NodeExecution,
        where: n.flow_execution_id == ^id and n.status == "halted",
        where: not is_nil(n.wait_event_type),
        order_by: n.started_at,
        limit: 1,
        select: n.wait_event_type
    )
  end

  # The public URL of the parent also receives the event a sub-flow waits for
  defp announce_wait(nil, _event_type), do: :ok

  defp announce_wait(parent_id, event_type) do
    case Repo.one(FlowExecutionQueries.locked(parent_id)) do
      %FlowExecution{status: "halted"} = parent ->
        update!(parent, wait_event_type: event_type)
        announce_wait(parent.parent_execution_id, event_type)

      _running_or_ended ->
        :ok
    end
  end

  defp answer(node, payload) do
    duration_ms = DateTime.diff(DateTime.utc_now(), node.started_at, :millisecond)

    {:ok, _node} =
      FlowExecutions.complete_node_execution(
        node,
        %{"output" => payload, "state" => node.output["state"]},
        duration_ms
      )
  end

  defp wake_parent(%FlowExecution{parent_execution_id: nil}), do: nil

  defp wake_parent(%FlowExecution{parent_execution_id: parent_id}) do
    case Repo.one(FlowExecutionQueries.locked(parent_id)) do
      %FlowExecution{status: "halted"} = parent -> wake(parent)
      _running_or_ended -> nil
    end
  end

  defp wake(%FlowExecution{status: "halted"} = execution),
    do: update!(execution, status: "running", lease_until: nil, wait_event_type: nil)

  defp wake(execution), do: execution

  defp update!(execution, changes),
    do: execution |> Ecto.Changeset.change(changes) |> Repo.update!()
end
