defmodule Blackboex.FlowExecutor.Rehearsal do
  @moduledoc """
  A test of a flow that does nothing outside of it.

  The execution has the `answers` of the outside: the value that each step gives, by its id. There
  are two kinds of test:

  - `fix`: the answers are the ones of the execution that failed. Without one, because the step did
    not run or because the fix changed it, the test stops there. A person can allow that call, and
    the test continues. The proof of a flow that the AI wrote (`Blackboex.FlowAgent.Proof`) is one
    too, with the answers of an example.
  - `case`: a test of quality. The AI really works, because it is what the test is about, but its
    tools give the answers of the case, under `step:tool`. Without an answer the test fails.

  Nothing is undone, and nobody waits for a delay.
  """

  alias Blackboex.FlowExecutions.FlowExecution
  alias Blackboex.FlowExecutor.Ai.Tools
  alias Blackboex.FlowExecutor.DefinitionParser
  alias Blackboex.FlowExecutor.Node
  alias Blackboex.FlowExecutor.Nodes
  alias Blackboex.FlowExecutor.ParsedNode
  alias Blackboex.FlowExecutor.Replay

  @type t :: %{kind: :fix | :case, answers: map(), allowed: [String.t()]}
  @typedoc "A step that reaches the outside, or a tool of an AI step. `key` is the one in `answers`."
  @type outside :: %{key: String.t(), type: String.t(), name: String.t(), step: String.t() | nil}

  @spec new(FlowExecution.t()) :: t() | nil
  def new(%FlowExecution{kind: "fix"} = test), do: rehearsal(:fix, test)
  def new(%FlowExecution{kind: "case"} = test), do: rehearsal(:case, test)
  def new(_execution), do: nil

  defp rehearsal(kind, test),
    do: %{kind: kind, answers: test.answers, allowed: test.allowed_nodes}

  # ── While it runs ────────────────────────────────────────────

  @doc "`:run` when the node must really run."
  @spec answer(ParsedNode.t(), Node.arguments(), Node.context()) ::
          :run | {:ok, map()} | {:wait, map()} | {:error, String.t()}
  def answer(node, arguments, %{rehearsal: %{kind: kind} = rehearsal}) do
    cond do
      node.type == :delay ->
        {:ok, %{output: arguments.input, state: arguments.state}}

      runs?(node, rehearsal) ->
        :run

      is_map_key(rehearsal.answers, node.id) ->
        {:ok, give(node, rehearsal.answers[node.id], arguments)}

      kind == :fix ->
        {:wait, %{}}

      true ->
        {:error, "the test has no answer for this step"}
    end
  end

  def answer(_node, _arguments, _context), do: :run

  # What is read from the project is real, unless the test says what is there
  defp runs?(%{type: type, id: id}, rehearsal)
       when type in [:table, :knowledge] and is_map_key(rehearsal.answers, id),
       do: false

  defp runs?(%{type: :ai}, %{kind: :case}), do: true
  defp runs?(node, rehearsal), do: not Nodes.external?(node) or node.id in rehearsal.allowed

  @doc "The answer for the call of a tool. `:run` when it must really run."
  @spec tool_answer(Tools.tool(), map(), Node.context()) ::
          :run | {:ok, term()} | {:error, String.t()}
  def tool_answer(tool, arguments, %{rehearsal: %{kind: :case} = rehearsal, node_id: node_id}) do
    if Tools.outside?(tool, arguments) do
      with :error <- Map.fetch(rehearsal.answers, key(node_id, tool)),
           do: {:error, "the test has no answer for the tool #{tool.name}"}
    else
      :run
    end
  end

  def tool_answer(_tool, _arguments, _context), do: :run

  # What the node leaves for the next ones, as when it really runs
  defp give(%{type: :approval}, decision, %{input: input, state: state}) do
    branch = if decision["status"] == "approved", do: 0, else: 1
    %{output: input, state: Map.put(state, "approval", decision), branch: branch}
  end

  defp give(%{type: :webhook_wait}, value, %{state: state}), do: %{output: value, state: state}

  defp give(node, value, %{state: state}),
    do: %{output: value, state: Map.put(state, state_key(node), value)}

  defp state_key(%{type: :http_request}), do: "http_response"
  defp state_key(%{type: :sub_flow}), do: "sub_flow_result"

  defp state_key(node) do
    {_module, options} = Nodes.fetch(node)
    options[:state_key]
  end

  # ── The answers ──────────────────────────────────────────────

  @doc "What the outside answered in an execution, for the steps that did not change since."
  @spec saved_answers(FlowExecution.t(), map()) :: map()
  def saved_answers(source, definition) do
    old = Map.new(nodes(source.definition), &{&1.id, &1})
    results = Replay.results(source)

    for node <- nodes(definition),
        Nodes.external?(node) and Nodes.same?(old[node.id], node),
        # A step that was left out by its condition only let its input go on
        %{"output" => _value} = result when not is_map_key(result, "skipped") <- [
          results[node.id]
        ],
        into: %{},
        do: {node.id, value(node, result)}
  end

  defp value(%{type: :approval}, result), do: result["state"]["approval"]
  defp value(_node, result), do: result["output"]

  @doc "What the tools of the AI answered in an execution, the last time that each one worked."
  @spec saved_tool_answers(FlowExecution.t(), map()) :: map()
  def saved_tool_answers(source, definition) do
    steps = Map.new(source.node_executions, &{&1.node_id, &1.steps})

    for node <- nodes(definition),
        tool <- tools(node, source.project_id),
        step <- steps[node.id] || [],
        step.name == tool.name and step.status == "completed",
        Tools.outside?(tool, step.arguments),
        into: %{},
        do: {key(node.id, tool), step.result}
  end

  @doc "The steps and the tools of a flow whose answers a case needs."
  @spec outside(Ecto.UUID.t(), map() | nil) :: [outside()]
  def outside(project_id, definition) do
    Enum.flat_map(nodes(definition), fn
      %{type: :ai} = node ->
        for tool <- tools(node, project_id), Tools.outside?(tool, nil) do
          %{
            key: key(node.id, tool),
            type: tool.target_type,
            name: tool.target.name,
            step: name(node)
          }
        end

      node ->
        if Nodes.external?(node),
          do: [%{key: node.id, type: to_string(node.type), name: name(node), step: nil}],
          else: []
    end)
  end

  defp tools(%{type: :ai, data: data}, project_id),
    do: Tools.existing(data["tools"] || [], project_id)

  defp tools(_node, _project_id), do: []

  defp key(node_id, tool), do: "#{node_id}:#{tool.name}"
  defp name(node), do: node.data["name"] || node.id

  defp nodes(definition) do
    case DefinitionParser.read(definition || %{}) do
      {:ok, nodes, _edges} -> nodes
      {:error, _reason} -> []
    end
  end
end
