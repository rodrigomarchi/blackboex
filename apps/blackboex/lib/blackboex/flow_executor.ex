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
    Check,
    CodeValidator,
    DefinitionParser,
    EnvResolver,
    Graph,
    Nodes,
    Rehearsal,
    Replay,
    Runner,
    SchemaValidator
  }

  alias Blackboex.FlowExecutor.Ai.Writing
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
  @spec execute_sync(Flow.t(), term(), map()) :: outcome() | {:error, Ecto.Changeset.t()}
  def execute_sync(%Flow{} = flow, input, origin \\ %{}) do
    with {:ok, execution} <- FlowExecutions.create_execution(flow, input, origin),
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
  If an input has what the Start step asks for. What is inside the `unknown` fields does not
  matter: for an example of an input, when that part is only known in each run.
  """
  @spec accepts?(Flow.t(), map(), [String.t()]) :: boolean()
  def accepts?(%Flow{} = flow, input, unknown \\ []) do
    case SchemaValidator.validate_payload(input, Flow.payload_schema(flow)) do
      {:ok, _input} -> true
      {:error, errors} -> Enum.all?(errors, &(hd(String.split(&1.field, [".", "["])) in unknown))
    end
  end

  @doc "If a flow can run when another one fails: its Start step works with what it receives."
  @spec accepts_failure?(Flow.t()) :: boolean()
  def accepts_failure?(%Flow{} = flow) do
    example = %{
      "flow_id" => "text",
      "flow_name" => "text",
      "execution_id" => "text",
      "error" => "text",
      "node" => %{"id" => "text", "name" => "text"},
      "input" => %{},
      "failed_at" => "text"
    }

    accepts?(flow, example, ["input"])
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

  # ── From the data of an execution that ended ─────────────────

  @doc "Creates an execution that continues that work. `execute/1` runs it."
  @spec run_again(FlowExecution.t(), String.t() | nil) ::
          {:ok, FlowExecution.t()} | {:error, Replay.error()}
  defdelegate run_again(execution, from_node_id \\ nil), to: Replay

  @spec reused_nodes(FlowExecution.t(), String.t() | nil) :: [String.t()]
  defdelegate reused_nodes(execution, from_node_id \\ nil), to: Replay

  @doc "Creates an execution of one node. `execute/1` runs it."
  @spec test_node(FlowExecution.t(), String.t(), map()) ::
          {:ok, FlowExecution.t()} | {:error, Replay.error()}
  defdelegate test_node(execution, node_id, definition), to: Replay

  @doc "Creates an execution that tests a definition. `execute/1` runs it."
  @spec test_fix(FlowExecution.t(), map()) :: {:ok, FlowExecution.t()} | {:error, Replay.error()}
  defdelegate test_fix(execution, definition), to: Replay

  @doc "What a node received in an execution, with the connections of `definition`."
  @spec received(FlowExecution.t(), String.t(), map()) ::
          {:ok, %{input: term(), state: map()}} | {:error, :not_found}
  defdelegate received(execution, node_id, definition), to: Replay

  @doc """
  The ids of the nodes before a node, and how many of them can arrive: with `:many`, its input has
  the result of each one by its id. The flow can be one that is not finished.
  """
  @spec entries(map(), String.t()) :: %{arrives: :one | :many, nodes: [String.t()]}
  def entries(definition, node_id) do
    case DefinitionParser.read(definition) do
      {:ok, nodes, edges} ->
        graph = Graph.new(nodes, edges)
        %{arrives: Graph.arrives(graph, node_id), nodes: Graph.previous(graph, node_id)}

      {:error, _reason} ->
        %{arrives: :one, nodes: []}
    end
  end

  @doc "The nodes of a definition in the order they run. `follow?` says if an edge counts."
  @spec walk(map() | nil, (map() -> boolean())) :: [map()]
  def walk(definition, follow? \\ fn _edge -> true end) do
    nodes = (definition || %{})["nodes"] || []
    edges = Enum.filter((definition || %{})["edges"] || [], follow?)
    starts = for %{"type" => "start", "id" => id} <- nodes, do: id
    by_id = Map.new(nodes, &{&1["id"], &1})

    for id <- Graph.order(starts, Enum.group_by(edges, & &1["source"], & &1["target"])),
        node = by_id[id],
        do: node
  end

  @doc "The steps, and the tools of the AI, whose answers a test of quality needs."
  @spec outside(Flow.t()) :: [Rehearsal.outside()]
  def outside(%Flow{} = flow), do: Rehearsal.outside(flow.project_id, flow.definition)

  @doc """
  What the outside answered in an execution, for the steps and tools of `definition`. The execution
  comes from `FlowExecutions`, with the steps of its nodes.
  """
  @spec answers(FlowExecution.t(), map()) :: map()
  def answers(execution, definition) do
    keys = Enum.map(Rehearsal.outside(execution.project_id, definition), & &1.key)

    execution
    |> FlowExecutions.load_plan()
    |> Rehearsal.saved_answers(definition)
    |> Map.merge(Rehearsal.saved_tool_answers(execution, definition))
    |> Map.take(keys)
  end

  @doc "Lets the test of a fix call the outside in the node where it stopped, and continues it."
  @spec allow_call(FlowExecution.t(), String.t()) :: outcome() | {:error, :not_waiting}
  def allow_call(%FlowExecution{kind: "fix"} = test, node_id) do
    with {:ok, _test} <- FlowExecutions.allow_node(test.id, node_id), do: execute(test.id)
  end

  @doc "Whether a node changes or calls something outside the flow."
  @spec calls_outside?(atom() | String.t(), map() | nil) :: boolean()
  defdelegate calls_outside?(type, data \\ nil), to: Nodes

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
    execution = FlowExecutions.load_plan(execution)

    case run_nodes(execution) do
      {:ok, output} -> complete(execution, output)
      {:halted, node_ids} -> halt(execution, node_ids)
      {:error, reason} -> fail(execution, Check.sentence(reason, step_names(execution)))
    end
  end

  defp run_nodes(execution) do
    definition = execution.definition || %{}

    with :ok <- BlackboexFlow.validate(definition),
         {:ok, resolved} <- EnvResolver.resolve(definition, execution.project_id),
         {:ok, flow} <- DefinitionParser.parse(resolved),
         only = if(execution.kind == "node", do: execution.target_node_id),
         :ok <- CodeValidator.validate_flow(to_validate(flow, only)) do
      origin = FlowExecutions.origin(execution)

      Runner.run(flow, execution.input, execution.node_executions, %{
        only: only,
        undo: execution.kind == "run",
        rehearsal: Rehearsal.new(execution),
        execution_id: execution.id,
        flow_id: execution.flow_id,
        interface_id: origin.interface_id,
        request: execution.shared_state["request"],
        resume_url: resume_url(execution, flow),
        organization_id: execution.organization_id,
        project_id: execution.project_id,
        user_id: execution.flow.user_id,
        env: ProjectEnvVars.load_runtime_map(execution.project_id),
        depth: origin.depth,
        chat: execution.conversation_id != nil,
        writes: writes(execution, flow)
      })
    end
  end

  # Only a flow that waits for another system has something to tell it
  defp resume_url(execution, flow) do
    if Enum.any?(flow.nodes, &(&1.type == :webhook_wait)),
      do: FlowExecutions.resume_url(execution.flow, execution.id)
  end

  # Nobody reads the answer of a test while the model writes it
  defp writes(%{kind: "run", conversation_id: id}, flow) when id != nil, do: Writing.steps(flow)
  defp writes(_execution, _flow), do: []

  # An error in another node does not stop the test of this one
  defp to_validate(flow, nil), do: flow
  defp to_validate(flow, only), do: %{flow | nodes: Enum.filter(flow.nodes, &(&1.id == only))}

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

  # An error flow that fails does not start another, and a test does not start one. A sub-flow
  # makes the flow that called it fail, and that one starts its own
  defp run_error_flow(
         %FlowExecution{kind: "run", parent_execution_id: nil, failed_execution_id: nil} = failed
       ) do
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
    if execution.conversation_id, do: Writing.ended(execution.id)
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

  defp step_names(%{definition: %{"nodes" => nodes}}) when is_list(nodes) do
    for %{"id" => id, "data" => %{"name" => name}} <- nodes,
        name not in [nil, ""],
        into: %{},
        do: {id, name}
  end

  defp step_names(_execution), do: %{}
end
