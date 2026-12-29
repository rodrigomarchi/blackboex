defmodule Blackboex.FlowExecutor.Nodes.Condition do
  @moduledoc """
  Reactor step for Condition nodes.
  Evaluates an expression that returns a branch index (0-based integer).
  The output includes the branch index, the input value, and the current state.

  Wrapped in a Task with timeout to prevent infinite loops.
  """

  use Reactor.Step

  alias Blackboex.FlowExecutor.CodeEvaluator
  alias Blackboex.FlowExecutor.Nodes.Helpers
  alias Blackboex.FlowExecutor.Nodes.TimeoutRetry

  @impl true
  @spec run(Reactor.inputs(), Reactor.context(), keyword()) :: {:ok, map()} | {:error, any()}
  def run(arguments, _context, options) do
    expression = Keyword.fetch!(options, :expression)
    timeout_ms = Keyword.get(options, :timeout_ms, 5_000)
    {input, state} = Helpers.extract_input_and_state(arguments)

    if input == :__branch_skipped__ do
      # This condition sits on an already-skipped branch. Propagate the skip to
      # every downstream port by returning a branch index that cannot match any
      # edge's source_port (branch_gate/2 in ReactorBuilder treats a mismatch
      # as :__branch_skipped__).
      {:ok, %{branch: :__branch_skipped__, value: :__branch_skipped__, state: state}}
    else
      execute_with_timeout(expression, input, state, timeout_ms)
    end
  end

  @impl true
  defdelegate compensate(reason, arguments, context, options), to: TimeoutRetry

  @impl true
  defdelegate backoff(reason, arguments, context, options), to: TimeoutRetry

  defp execute_with_timeout(expression, input, state, timeout_ms) do
    Helpers.execute_with_timeout(
      fn ->
        try do
          bindings = [input: input, state: state]

          case CodeEvaluator.eval!(expression, bindings) do
            index when is_integer(index) and index >= 0 ->
              {:ok, %{branch: index, value: input, state: state}}

            other ->
              {:error,
               "condition expression must return a non-negative integer, got: #{inspect(other)}"}
          end
        rescue
          e -> {:error, Exception.message(e)}
        end
      end,
      timeout_ms
    )
  end
end
