defmodule Blackboex.FlowExecutor.NodeRunner do
  @moduledoc """
  Runs one node: its skip condition, the node and its retries.

  Between retries it waits 500 ms, then twice as long each time, up to 10 s.
  """

  alias Blackboex.FlowExecutions.Json
  alias Blackboex.FlowExecutor.CodeEvaluator
  alias Blackboex.FlowExecutor.Node
  alias Blackboex.FlowExecutor.Nodes
  alias Blackboex.FlowExecutor.Nodes.Helpers
  alias Blackboex.FlowExecutor.ParsedNode
  alias Blackboex.FlowExecutor.Rehearsal

  @default_retries 3
  @skip_timeout_ms 5_000

  @doc "Runs the node. A result is JSON, with text keys."
  @spec run(ParsedNode.t(), Node.arguments(), Node.context()) ::
          {:ok, map()} | {:error, String.t()} | {:wait, map()}
  def run(node, arguments, context) do
    if skip?(node.data["skip_condition"], arguments) do
      Json.normalize(%{output: arguments.input, state: arguments.state, skipped: true})
    else
      case Rehearsal.answer(node, arguments, context) do
        :run -> run_module(node, arguments, context)
        {:ok, answer} -> Json.normalize(answer)
        other -> other
      end
    end
  end

  @doc "Reverts a node that completed, with the same retries. `:nothing` when it has no undo."
  @spec undo(ParsedNode.t(), map(), Node.arguments(), Node.context()) ::
          :ok | :nothing | {:error, String.t()}
  def undo(_node, %{"skipped" => true}, _arguments, _context), do: :nothing

  def undo(node, %{"output" => output}, arguments, context) do
    if Nodes.undoes?(node) do
      {module, options} = Nodes.fetch(node)
      arguments = Map.put(arguments, :project_id, context[:project_id])

      undo = fn -> call_undo(module, [output, arguments, context, options]) end
      retries = options[:max_retries] || @default_retries
      with {:ok, _nothing} <- attempt(undo, module, retries, 0), do: :ok
    else
      :nothing
    end
  end

  # ── Private ──────────────────────────────────────────────────

  defp run_module(node, arguments, context) do
    {module, options} = Nodes.fetch(node)
    arguments = Map.put(arguments, :project_id, context[:project_id])
    retries = options[:max_retries] || @default_retries
    attempt(fn -> module.run(arguments, context, options) end, module, retries, 0)
  end

  defp call_undo(module, arguments) do
    with :ok <- callback(module, :undo, arguments), do: {:ok, %{}}
  end

  defp attempt(run, module, retries, try) do
    case call(run) do
      {:ok, result} ->
        Json.normalize(result)

      {:wait, wait} ->
        {:wait, wait}

      {:error, reason} ->
        if try < retries and callback(module, :retry?, [reason]) do
          Process.sleep(min(500 * Integer.pow(2, try), 10_000))
          attempt(run, module, retries, try + 1)
        else
          {:error, message(reason) <> tries(try + 1)}
        end
    end
  end

  defp call(run) do
    run.()
  rescue
    error -> {:error, Exception.message(error)}
  end

  # An optional callback of the node. `false` when the node does not have it
  defp callback(module, name, args) do
    Code.ensure_loaded?(module) and function_exported?(module, name, length(args)) and
      apply(module, name, args)
  end

  defp message(reason) when is_binary(reason), do: reason
  defp message({:security_violation, reasons}), do: Enum.join(reasons, "; ")
  defp message(reason), do: inspect(reason)

  defp tries(1), do: ""
  defp tries(count), do: " (tried #{count} times)"

  defp skip?(expression, %{input: input, state: state})
       when is_binary(expression) and expression != "" do
    # An expression that fails does not skip the node
    result =
      Helpers.execute_with_timeout(
        fn ->
          call(fn -> {:ok, CodeEvaluator.eval!(expression, input: input, state: state)} end)
        end,
        @skip_timeout_ms
      )

    result == {:ok, true}
  end

  defp skip?(_expression, _arguments), do: false
end
