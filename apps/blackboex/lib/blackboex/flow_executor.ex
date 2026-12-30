defmodule Blackboex.FlowExecutor do
  @moduledoc """
  Public facade for executing flows.

  Everything goes through `execute/1`: it takes an execution from the database and runs the
  nodes that are not saved yet. A new execution, one that got its event and one that a deploy
  interrupted are the same to it.
  """

  alias Blackboex.Approvals
  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutions.FlowExecution

  alias Blackboex.FlowExecutor.{
    BlackboexFlow,
    CodeValidator,
    DefinitionParser,
    EnvResolver,
    Runner
  }

  alias Blackboex.Flows
  alias Blackboex.Flows.Flow
  alias Blackboex.ProjectEnvVars
  alias Blackboex.Repo
  alias Blackboex.Workers.FlowExecutionWorker

  # A flow that kills the server each time it runs must not do it forever
  @max_recoveries 20

  @type outcome ::
          {:ok, %{output: term(), execution_id: Ecto.UUID.t(), duration_ms: non_neg_integer()}}
          | {:ok, %{halted: true, execution_id: Ecto.UUID.t(), event_type: String.t() | nil}}
          | {:ok, %{running: true, execution_id: Ecto.UUID.t()}}
          | {:error, %{error: String.t(), execution_id: Ecto.UUID.t()}}

  @doc "Runs a flow and waits for it to end, or to stop at a node that waits."
  @spec execute_sync(Flow.t(), term()) :: outcome() | {:error, Ecto.Changeset.t()}
  def execute_sync(%Flow{} = flow, input) do
    with {:ok, execution} <- FlowExecutions.create_execution(flow, input),
         do: execute(execution.id)
  end

  @doc "Leaves a flow to run in the background."
  @spec execute_async(Flow.t(), term(), map()) ::
          {:ok, %{execution_id: Ecto.UUID.t()}} | {:error, term()}
  def execute_async(%Flow{} = flow, input, origin \\ %{}) do
    Repo.transact(fn ->
      with {:ok, execution} <- FlowExecutions.create_execution(flow, input, origin),
           {:ok, _job} <- FlowExecutionWorker.enqueue(execution.id),
           do: {:ok, %{execution_id: execution.id}}
    end)
  end

  @doc """
  Runs an execution until it ends or waits. Does nothing when it already ended, waits, or
  another process is running it. Returns how the execution is now.
  """
  @spec execute(Ecto.UUID.t()) :: outcome()
  def execute(execution_id) do
    with {:ok, execution} <- FlowExecutions.claim(execution_id), do: run(execution)
    execution_id |> FlowExecutions.get_execution() |> outcome()
  end

  @doc """
  Gives a payload to the node that waits for an event, and continues the flow. The node can
  also be in a sub-flow.
  """
  @spec resume(Ecto.UUID.t(), String.t(), map()) :: outcome() | {:error, :not_waiting}
  def resume(execution_id, event_type, payload) do
    with {:error, :not_waiting} <-
           FlowExecutions.resume(execution_id, {:event, event_type}, payload),
         {:error, :not_waiting} <- resume_child(execution_id, event_type, payload) do
      {:error, :not_waiting}
    else
      :ok -> execute(execution_id)
    end
  end

  @doc "Continues the executions whose process died."
  @spec recover_interrupted() :: :ok
  def recover_interrupted do
    for execution <- FlowExecutions.list_interrupted(),
        do: {:ok, _job} = FlowExecutionWorker.enqueue(execution.id)

    :ok
  end

  # ── Private ──────────────────────────────────────────────────

  defp resume_child(execution_id, event_type, payload) do
    execution_id
    |> FlowExecutions.waiting_children()
    |> Enum.find_value({:error, :not_waiting}, fn child ->
      if resume(child.id, event_type, payload) != {:error, :not_waiting}, do: :ok
    end)
  end

  defp run(%FlowExecution{recoveries: recoveries} = execution) when recoveries > @max_recoveries,
    do: fail(execution, "the server stopped #{recoveries} times while this flow ran")

  defp run(%FlowExecution{} = execution) do
    case run_nodes(FlowExecutions.load_plan(execution)) do
      {:ok, output} -> complete(execution, output)
      {:halted, node_ids} -> halt(execution, node_ids)
      {:error, reason} -> fail(execution, format_error(reason))
    end
  end

  defp run_nodes(execution) do
    definition = execution.definition || %{}

    with :ok <- BlackboexFlow.validate(definition),
         {:ok, resolved} <- EnvResolver.resolve(definition, execution.project_id),
         {:ok, flow} <- DefinitionParser.parse(resolved),
         :ok <- CodeValidator.validate_flow(flow) do
      Runner.run(flow, execution.input, execution.node_executions, %{
        execution_id: execution.id,
        organization_id: execution.organization_id,
        project_id: execution.project_id,
        user_id: execution.flow.user_id,
        env: ProjectEnvVars.load_runtime_map(execution.project_id),
        depth: FlowExecutions.depth(execution)
      })
    end
  end

  defp complete(execution, output) do
    finish(execution, fn execution ->
      duration_ms = DateTime.diff(DateTime.utc_now(), execution.started_at, :millisecond)
      FlowExecutions.complete_execution(execution, output, duration_ms)
    end)
  end

  defp fail(execution, message) do
    finish(execution, fn execution ->
      with {:ok, failed} <- FlowExecutions.fail_execution(execution, message),
           {:ok, _run} <- run_error_flow(failed),
           :ok <- Approvals.cancel(failed.id),
           do: {:ok, failed}
    end)

    Approvals.broadcast(execution.project_id)
    FlowExecutions.cancel_children(execution.id, "the flow that started this one failed")
  end

  # An error flow that fails does not start another. A sub-flow makes the flow that called it
  # fail, and that one starts its own
  defp run_error_flow(%FlowExecution{parent_execution_id: nil, failed_execution_id: nil} = failed) do
    flow = Flows.get_flow(failed.organization_id, failed.flow_id)

    case Flows.error_flow(flow) do
      nil ->
        {:ok, nil}

      error_flow ->
        execute_async(error_flow, failure(failed, flow), %{failed_execution_id: failed.id})
    end
  end

  defp run_error_flow(_failed), do: {:ok, nil}

  defp failure(failed, flow) do
    failed = FlowExecutions.load_plan(failed)
    nodes = failed.definition["nodes"] || []
    failed_node = Enum.find(failed.node_executions, &(&1.status == "failed"))
    node = failed_node && Enum.find(nodes, &(&1["id"] == failed_node.node_id))

    %{
      flow_id: failed.flow_id,
      flow_name: flow.name,
      execution_id: failed.id,
      error: failed.error,
      node: node && %{id: node["id"], name: node["data"]["name"]},
      input: failed.input,
      failed_at: failed.finished_at
    }
  end

  defp finish(execution, fun) do
    parent = FlowExecutions.finish(execution.id, fun)
    if parent, do: {:ok, _job} = FlowExecutionWorker.enqueue(parent.id)
    :ok
  end

  defp halt(execution, node_ids) do
    case FlowExecutions.halt(execution.id, node_ids) do
      :halted -> :ok
      # An event arrived while other nodes were running
      :continue -> run(execution)
    end
  end

  defp outcome(%FlowExecution{id: id, status: "completed"} = execution),
    do: {:ok, %{output: execution.output, execution_id: id, duration_ms: execution.duration_ms}}

  defp outcome(%FlowExecution{id: id, status: "failed", error: error}),
    do: {:error, %{error: error, execution_id: id}}

  defp outcome(%FlowExecution{id: id, status: "halted", wait_event_type: event_type}),
    do: {:ok, %{halted: true, execution_id: id, event_type: event_type}}

  defp outcome(%FlowExecution{id: id}), do: {:ok, %{running: true, execution_id: id}}

  defp format_error(error) when is_binary(error), do: error
  defp format_error(error), do: inspect(error)
end
