defmodule Blackboex.FlowExecutor.Nodes.Condition do
  @moduledoc """
  Runs Condition nodes.
  Evaluates an expression that returns a branch index (0-based integer).
  The output includes the branch index, the input value, and the current state.

  Wrapped in a Task with timeout to prevent infinite loops.
  """

  @behaviour Blackboex.FlowExecutor.Node

  alias Blackboex.FlowExecutor.CodeEvaluator
  alias Blackboex.FlowExecutor.Node
  alias Blackboex.FlowExecutor.Nodes.Helpers

  @impl true
  @spec run(Node.arguments(), Node.context(), keyword()) :: {:ok, map()} | {:error, any()}
  def run(arguments, _context, options) do
    expression = Keyword.fetch!(options, :expression)
    timeout_ms = Keyword.get(options, :timeout_ms, 5_000)
    %{input: input, state: state} = arguments

    execute_with_timeout(expression, input, state, timeout_ms)
  end

  @impl true
  defdelegate retry?(reason), to: Helpers, as: :timeout?

  defp execute_with_timeout(expression, input, state, timeout_ms) do
    Helpers.execute_with_timeout(
      fn ->
        try do
          bindings = [input: input, state: state]

          case CodeEvaluator.eval!(expression, bindings) do
            index when is_integer(index) and index >= 0 ->
              {:ok, %{branch: index, output: input, state: state}}

            other ->
              {:error,
               "The condition must give the number of a way out (0, 1, 2…), and it gave #{Helpers.shown(other)}"}
          end
        rescue
          e -> {:error, Exception.message(e)}
        end
      end,
      timeout_ms
    )
  end
end
