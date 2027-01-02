defmodule Blackboex.FlowExecutor.Nodes.Fail do
  @moduledoc """
  Runs Fail/Error nodes.
  Evaluates a user-defined message expression and returns an error tuple,
  unconditionally terminating the flow with that message.

  The message expression has access to `input` and `state` bindings.
  If `include_state: true`, the variables are appended to the message.
  """

  @behaviour Blackboex.FlowExecutor.Node

  alias Blackboex.FlowExecutor.CodeEvaluator
  alias Blackboex.FlowExecutor.Node
  alias Blackboex.FlowExecutor.Nodes.Helpers

  @impl true
  @spec run(Node.arguments(), Node.context(), keyword()) :: {:error, String.t()}
  def run(arguments, _context, options) do
    message_expr = Keyword.fetch!(options, :message)
    include_state = Keyword.get(options, :include_state, false)
    timeout_ms = Keyword.get(options, :timeout_ms, 5_000)
    %{input: input, state: state} = arguments
    evaluate_message(message_expr, input, state, include_state, timeout_ms)
  end

  defp evaluate_message(message_expr, input, state, include_state, timeout_ms) do
    result =
      Helpers.execute_with_timeout(
        fn ->
          try do
            bindings = [input: input, state: state]
            {:ok, to_string(CodeEvaluator.eval!(message_expr, bindings))}
          rescue
            e -> {:error, Exception.message(e)}
          end
        end,
        timeout_ms
      )

    case result do
      {:ok, msg} when include_state ->
        {:error, "#{msg}\nVariables: #{variables(state)}"}

      {:ok, msg} ->
        {:error, msg}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp variables(state) do
    case Jason.encode(state) do
      {:ok, json} -> json
      {:error, _reason} -> inspect(state)
    end
  end
end
