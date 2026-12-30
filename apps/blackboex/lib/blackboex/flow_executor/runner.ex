defmodule Blackboex.FlowExecutor.Runner do
  @moduledoc """
  Walks the nodes of a flow, from the start node to the end nodes.

  A flow is a tree: a node has one input, so it runs as soon as the previous one completes.
  Branches run at the same time, each node in its own process. This process saves what they
  return, and renews the lease of the execution.

  A node that is already saved does not run again: its saved output is used. That is the only
  way an execution continues, after an event and after a deploy.

  When a node fails, no other node starts. The nodes that completed are undone, last first. A
  result of another execution (`reused`) is never undone, and a test undoes nothing.

  With `:only` in the context, that node runs and no other.
  """

  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor.NodeRunner
  alias Blackboex.FlowExecutor.ParsedFlow
  alias Blackboex.Workers.FlowExecutionWorker

  @max_nodes 100
  @max_edges 500
  @renew_ms 20_000

  @no_result "no branch produced a result — all end nodes were skipped. " <>
               "Check that the condition expression returns a valid branch index (0-based) " <>
               "matching the connected output ports."

  # results: what each completed node returned, or :skipped
  # completed: ids of the nodes that completed, last first
  # running: the task of each node that runs now
  # waiting: ids of the nodes that wait for an event
  defstruct [:flow, :nodes, :children, :parents, :input, :context, :tasks, :error] ++
              [results: %{}, completed: [], running: %{}, waiting: [], renewed_at: 0]

  @doc "Runs the nodes that are not in `saved`. `{:halted, ids}` are the nodes that wait."
  @spec run(ParsedFlow.t(), term(), [FlowExecutions.NodeExecution.t()], map()) ::
          {:ok, term()} | {:halted, [String.t()]} | {:error, String.t()}
  def run(%ParsedFlow{nodes: nodes, edges: edges}, _input, _saved, _context)
      when length(nodes) > @max_nodes or length(edges) > @max_edges,
      do: {:error, "flow exceeds maximum of #{@max_nodes} nodes or #{@max_edges} edges"}

  def run(%ParsedFlow{} = flow, input, saved, context) do
    flow = only(flow, context[:only])
    # Linked to this process: if it dies, the nodes stop too
    {:ok, tasks} = Task.Supervisor.start_link()

    run =
      restore(saved, %__MODULE__{
        flow: flow,
        nodes: Map.new(flow.nodes, &{&1.id, &1}),
        children: if(context[:only], do: %{}, else: Enum.group_by(flow.edges, & &1.source)),
        parents: Map.new(flow.edges, &{&1.target, &1.source}),
        input: input,
        context: context,
        tasks: tasks,
        renewed_at: now()
      })

    result = run |> visit(context[:only] || flow.start_node.id) |> await() |> conclude()
    Supervisor.stop(tasks)
    result
  end

  defp only(flow, nil), do: flow
  defp only(flow, id), do: %{flow | end_node_ids: [id]}

  # ── Continue from what is saved ──────────────────────────────

  defp restore(saved, run) do
    saved
    |> Enum.sort_by(& &1.finished_at, &earlier?/2)
    |> Enum.reduce(run, &restore_node/2)
  end

  defp earlier?(nil, _other), do: false
  defp earlier?(_one, nil), do: true
  defp earlier?(one, other), do: DateTime.compare(one, other) != :gt

  defp restore_node(%{status: "completed", reused: true} = saved, run),
    do: put_in(run.results[saved.node_id], saved.output)

  defp restore_node(%{status: "completed"} = saved, run),
    do: put_result(run, saved.node_id, saved.output)

  defp restore_node(%{status: "skipped"} = saved, run),
    do: put_in(run.results[saved.node_id], :skipped)

  defp restore_node(%{status: "failed"} = saved, run), do: %{run | error: saved.error}

  # Other nodes run again, to see if the decision or the flow they wait for is there
  defp restore_node(%{status: "halted", node_type: "webhook_wait"} = saved, run),
    do: %{run | waiting: [saved.node_id | run.waiting]}

  defp restore_node(_interrupted, run), do: run

  # ── Walk ─────────────────────────────────────────────────────

  defp visit(%{error: error} = run, _id) when error != nil, do: run

  defp visit(run, id) do
    case run.results do
      %{^id => result} -> follow(run, id, result)
      _not_saved -> if id in run.waiting, do: run, else: start(run, id)
    end
  end

  defp follow(run, id, result) do
    {taken, not_taken} =
      run.children |> Map.get(id, []) |> Enum.split_with(&taken?(&1, result))

    run = Enum.reduce(taken, run, &visit(&2, &1.target))
    skip(run, Enum.flat_map(not_taken, &branch(run, &1.target)))
  end

  defp taken?(edge, %{"branch" => branch}), do: edge.source_port == branch
  defp taken?(_edge, _result), do: true

  defp branch(run, id),
    do: [id | run.children |> Map.get(id, []) |> Enum.flat_map(&branch(run, &1.target))]

  defp skip(run, []), do: run

  defp skip(run, ids) do
    FlowExecutions.skip_nodes(run.context.execution_id, Enum.map(ids, &{&1, run.nodes[&1].type}))
    %{run | results: Map.merge(run.results, Map.from_keys(ids, :skipped))}
  end

  defp start(run, id) do
    node = run.nodes[id]
    saved = FlowExecutions.start_node_execution(run.context.execution_id, id, node.type)
    arguments = arguments(run, id)
    context = Map.merge(run.context, %{node_id: id, node_execution_id: saved.id})
    task = async(run, fn -> NodeRunner.run(node, arguments, context) end)
    put_in(run.running[task.ref], saved)
  end

  defp arguments(run, id) do
    case run.parents do
      %{^id => parent} ->
        %{input: run.results[parent]["output"], state: run.results[parent]["state"]}

      _start ->
        %{input: run.input, state: %{}}
    end
  end

  # ── Results ──────────────────────────────────────────────────

  defp await(%{running: running} = run) when running == %{}, do: run

  defp await(run) do
    run = renew(run)

    receive do
      {ref, result} when is_map_key(run.running, ref) ->
        Process.demonitor(ref, [:flush])
        run |> node_ended(ref, result) |> await()

      {:DOWN, ref, :process, _pid, reason} when is_map_key(run.running, ref) ->
        run |> node_ended(ref, {:error, "node crashed: #{crash(reason)}"}) |> await()
    after
      @renew_ms -> await(run)
    end
  end

  defp node_ended(run, ref, result) do
    {saved, running} = Map.pop!(run.running, ref)
    save(%{run | running: running}, saved, result)
  end

  defp save(run, saved, {:ok, result}) do
    duration_ms = DateTime.diff(DateTime.utc_now(), saved.started_at, :millisecond)
    {:ok, _saved} = FlowExecutions.complete_node_execution(saved, result, duration_ms)
    FlowExecutions.merge_shared_state(run.context.execution_id, result["state"])
    run |> put_result(saved.node_id, result) |> follow_unless_failed(saved.node_id, result)
  end

  defp save(run, saved, {:wait, wait}) do
    %{state: state} = arguments(run, saved.node_id)
    {:ok, _saved} = FlowExecutions.halt_node_execution(saved, wait, state)

    if timeout_ms = wait[:timeout_ms],
      do: FlowExecutionWorker.schedule_timeout(saved, timeout_ms)

    %{run | waiting: [saved.node_id | run.waiting]}
  end

  defp save(run, saved, {:error, message}) do
    {:ok, _saved} = FlowExecutions.fail_node_execution(saved, message)
    %{run | error: run.error || message}
  end

  defp put_result(run, id, result),
    do: %{run | results: Map.put(run.results, id, result), completed: [id | run.completed]}

  defp follow_unless_failed(%{error: nil} = run, id, result), do: follow(run, id, result)
  defp follow_unless_failed(run, _id, _result), do: run

  # ── End ──────────────────────────────────────────────────────

  defp conclude(%{error: nil, waiting: []} = run) do
    case Enum.find_value(run.flow.end_node_ids, &end_result(run.results[&1])) do
      %{"output" => output} -> {:ok, output}
      nil -> conclude(%{run | error: @no_result})
    end
  end

  defp conclude(%{error: nil, waiting: waiting}), do: {:halted, waiting}

  defp conclude(%{error: error} = run) do
    _undone = if run.context[:undo], do: Enum.reduce(run.completed, run, &undo/2)
    {:error, error}
  end

  defp end_result(%{} = result), do: result
  defp end_result(_skipped), do: nil

  defp undo(id, run) do
    arguments = arguments(run, id)
    context = Map.put(run.context, :node_id, id)

    task =
      async(run, fn -> NodeRunner.undo(run.nodes[id], run.results[id], arguments, context) end)

    await_undo(renew(run), task)
  end

  defp await_undo(run, task) do
    if Task.yield(task, @renew_ms), do: run, else: run |> renew() |> await_undo(task)
  end

  # ── Helpers ──────────────────────────────────────────────────

  defp async(run, fun) do
    trace = OpenTelemetry.Ctx.get_current()

    Task.Supervisor.async_nolink(run.tasks, fn ->
      OpenTelemetry.Ctx.attach(trace)
      fun.()
    end)
  end

  defp renew(run) do
    if now() - run.renewed_at >= @renew_ms do
      FlowExecutions.renew_lease(run.context.execution_id)
      %{run | renewed_at: now()}
    else
      run
    end
  end

  defp now, do: System.monotonic_time(:millisecond)

  defp crash({reason, stacktrace}) when is_list(stacktrace), do: crash(reason)
  defp crash(reason), do: inspect(reason)
end
