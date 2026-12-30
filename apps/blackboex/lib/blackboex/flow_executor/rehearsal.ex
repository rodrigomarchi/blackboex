defmodule Blackboex.FlowExecutor.Rehearsal do
  @moduledoc """
  The test of a fix. It must show if the fix works without repeating what the flow does outside.

  A node that reaches the outside gives the answer it gave in the execution that failed. When it
  has none, because it did not run or because the fix changed it, the test stops there. A person
  can allow that call, and the test continues. Nothing is undone, and nobody waits for a delay.
  """

  alias Blackboex.FlowExecutions.FlowExecution
  alias Blackboex.FlowExecutor.DefinitionParser
  alias Blackboex.FlowExecutor.Node
  alias Blackboex.FlowExecutor.Nodes
  alias Blackboex.FlowExecutor.ParsedNode

  @type t :: %{answers: %{String.t() => map()}, allowed: [String.t()]}

  @doc "What the test of `definition` can answer, from the execution that failed."
  @spec new(FlowExecution.t(), FlowExecution.t()) :: t()
  def new(test, source) do
    {:ok, before} = DefinitionParser.parse(source.definition)
    {:ok, now} = DefinitionParser.parse(test.definition)
    old = Map.new(before.nodes, &{&1.id, &1})
    parents = Map.new(before.edges, &{&1.target, &1.source})

    results =
      for %{status: "completed"} = saved <- source.node_executions,
          into: %{},
          do: {saved.node_id, saved.output}

    answers =
      for node <- now.nodes,
          Nodes.external?(node.type) and Nodes.same?(old[node.id], node),
          result = results[node.id],
          into: %{},
          do: {node.id, {result, added(result["state"], results[parents[node.id]]["state"])}}

    %{answers: answers, allowed: test.allowed_nodes}
  end

  @doc "`:run` when the node must really run."
  @spec answer(ParsedNode.t(), Node.arguments(), Node.context()) ::
          :run | {:ok, map()} | {:wait, map()}
  def answer(node, arguments, %{rehearsal: %{answers: answers, allowed: allowed}}) do
    cond do
      node.type == :delay -> {:ok, %{output: arguments.input, state: arguments.state}}
      not Nodes.external?(node.type) or node.id in allowed -> :run
      answer = answers[node.id] -> {:ok, with_state(answer, arguments.state)}
      true -> {:wait, %{}}
    end
  end

  def answer(_node, _arguments, _context), do: :run

  # The nodes before it may have left another state this time
  defp with_state({result, added}, state), do: Map.put(result, "state", Map.merge(state, added))

  defp added(state, before) do
    Map.reject(state || %{}, fn {key, value} -> Map.fetch(before || %{}, key) == {:ok, value} end)
  end
end
