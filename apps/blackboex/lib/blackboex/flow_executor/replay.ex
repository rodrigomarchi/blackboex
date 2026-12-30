defmodule Blackboex.FlowExecutor.Replay do
  @moduledoc """
  Creates an execution from the data of one that ended. There are three, and all of them run as
  any other execution, through `FlowExecutor.execute/1`:

  - `run_again/2` continues the work with the flow as it is saved now. The outside is called
  - `test_node/3` runs one node with what it received that time
  - `test_fix/2` runs a definition that is not saved yet. See `Blackboex.FlowExecutor.Rehearsal`

  A saved result is used again when nothing that led to it changed: the node, its connection
  and every node before it. So a node that was corrected runs, and what comes after it too.
  """

  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutions.FlowExecution
  alias Blackboex.FlowExecutor.DefinitionParser
  alias Blackboex.FlowExecutor.Nodes
  alias Blackboex.FlowExecutor.ParsedFlow
  alias Blackboex.Flows
  alias Blackboex.Repo

  @ended ["completed", "failed"]
  @waits_for_someone [:approval, :webhook_wait]

  @type error :: :not_ended | :not_found | :no_data | :waits_for_someone | Ecto.Changeset.t()

  @doc """
  Continues from a node. Without one, it is where the execution failed, or the start when it
  did not fail.
  """
  @spec run_again(FlowExecution.t(), String.t() | nil) ::
          {:ok, FlowExecution.t()} | {:error, error()}
  def run_again(source, from) do
    with {:ok, source, flow} <- load(source) do
      # An error flow that runs again is still one: when it fails, no other starts
      origin = %{
        kind: "run",
        target_node_id: from,
        failed_execution_id: source.failed_execution_id
      }

      create(flow, source, origin, reused(source, flow.definition, from))
    end
  end

  @doc "The ids of the nodes that `run_again/2` does not run."
  @spec reused_nodes(FlowExecution.t(), String.t() | nil) :: [String.t()]
  def reused_nodes(source, from) do
    case load(source) do
      {:ok, source, flow} -> reused(source, flow.definition, from)
      {:error, _reason} -> []
    end
  end

  @doc "`definition` can have changes that are not saved."
  @spec test_node(FlowExecution.t(), String.t(), map()) ::
          {:ok, FlowExecution.t()} | {:error, error()}
  def test_node(source, node_id, definition) do
    with {:ok, source, flow} <- load(source),
         {:ok, parsed} <- parse(definition),
         {:ok, node} <- find(parsed, node_id),
         :ok <- if(node.type in @waits_for_someone, do: {:error, :waits_for_someone}, else: :ok),
         {:ok, previous} <- previous(source, parsed, node_id) do
      flow = %{flow | definition: definition}
      create(flow, source, %{kind: "node", target_node_id: node_id}, previous)
    end
  end

  @spec test_fix(FlowExecution.t(), map()) :: {:ok, FlowExecution.t()} | {:error, error()}
  def test_fix(source, definition) do
    with {:ok, source, flow} <- load(source) do
      reused = walk(source, definition, nil, fn _node, _saved -> false end)
      create(%{flow | definition: definition}, source, %{kind: "fix"}, reused)
    end
  end

  # ── What is used again ───────────────────────────────────────

  defp reused(%{status: "completed"}, _definition, nil), do: []

  defp reused(source, definition, from),
    do: walk(source, definition, from, &undone?(source, &1, &2))

  defp walk(source, definition, from, runs?) do
    with {:ok, before} <- parse(source.definition || %{}),
         {:ok, now} <- parse(definition || %{}) do
      saved = Map.new(source.node_executions, &{&1.node_id, &1})
      children = Enum.group_by(now.edges, & &1.source, & &1.target)

      reuse? = fn id ->
        node = node(now, id)

        id != from and completed?(saved[id]) and same?(before, now, id) and
          not runs?.(node, saved[id])
      end

      take(now.start_node.id, children, reuse?)
    else
      # The new execution tells what is wrong with the definition
      _invalid -> []
    end
  end

  defp take(id, children, reuse?) do
    if reuse?.(id),
      do: [id | children |> Map.get(id, []) |> Enum.flat_map(&take(&1, children, reuse?))],
      else: []
  end

  defp completed?(saved), do: match?(%{status: "completed"}, saved)

  defp same?(before, now, id) do
    Nodes.same?(node(before, id), node(now, id)) and connection(before, id) == connection(now, id)
  end

  defp connection(parsed, id) do
    case Enum.find(parsed.edges, &(&1.target == id)) do
      nil -> nil
      edge -> {edge.source, edge.source_port}
    end
  end

  # The failure reverted what the node did, so it must do it again
  defp undone?(%{status: "failed"}, node, %{reused: false}), do: Nodes.undoes?(node)
  defp undone?(_source, _node, _saved), do: false

  defp previous(source, parsed, node_id) do
    case connection(parsed, node_id) do
      nil ->
        {:ok, []}

      {parent, _port} ->
        if Enum.any?(source.node_executions, &(&1.node_id == parent and completed?(&1))),
          do: {:ok, [parent]},
          else: {:error, :no_data}
    end
  end

  # ── Helpers ──────────────────────────────────────────────────

  defp load(%FlowExecution{status: status} = source) when status in @ended do
    source = FlowExecutions.load_plan(source)

    case Flows.get_flow(source.organization_id, source.flow_id) do
      nil -> {:error, :not_found}
      flow -> {:ok, source, flow}
    end
  end

  defp load(_running), do: {:error, :not_ended}

  defp parse(definition) do
    case DefinitionParser.parse(definition) do
      {:ok, parsed} -> {:ok, parsed}
      {:error, _reason} -> {:error, :not_found}
    end
  end

  defp find(parsed, id) do
    case node(parsed, id) do
      nil -> {:error, :not_found}
      node -> {:ok, node}
    end
  end

  defp node(%ParsedFlow{nodes: nodes}, id), do: Enum.find(nodes, &(&1.id == id))

  defp create(flow, source, origin, reused) do
    origin =
      Map.merge(origin, %{
        source_execution_id: source.id,
        shared_state: Map.take(source.shared_state, ["request"])
      })

    Repo.transact(fn ->
      with {:ok, execution} <- FlowExecutions.create_execution(flow, source.input, origin) do
        :ok = FlowExecutions.reuse_nodes(execution.id, source.id, reused)
        {:ok, execution}
      end
    end)
  end
end
