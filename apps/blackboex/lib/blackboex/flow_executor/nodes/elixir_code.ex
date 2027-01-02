defmodule Blackboex.FlowExecutor.Nodes.ElixirCode do
  @moduledoc """
  Runs Elixir Code nodes.
  Evaluates user-provided Elixir code with `input`, `state`, and `env` bindings.

  `FlowExecutor.CodeEvaluator` validates the code first. Code that uses anything outside
  the allowlist returns `{:error, {:security_violation, reasons}}`.

  The code can return:
  - A plain value → output is that value, state unchanged
  - A `{output, new_state}` tuple where new_state is a map → output + state updated
  """

  @behaviour Blackboex.FlowExecutor.Node

  alias Blackboex.FlowExecutor.CodeEvaluator
  alias Blackboex.FlowExecutor.EnvResolver
  alias Blackboex.FlowExecutor.Node
  alias Blackboex.FlowExecutor.Nodes.Helpers

  @impl true
  @spec run(Node.arguments(), Node.context(), keyword()) ::
          {:ok, map()} | {:error, {:security_violation, [String.t()]} | String.t()}
  def run(arguments, context, options) do
    code = Keyword.fetch!(options, :code)

    if String.trim(code) == "",
      do: {:error, "This step has no code yet"},
      else: run(code, arguments, context, options)
  end

  defp run(code, arguments, context, options) do
    timeout_ms = Keyword.get(options, :timeout_ms, 5_000)
    env = extract_env(context)
    %{input: input, state: state} = arguments

    case CodeEvaluator.validate(code) do
      {:ok, ast} ->
        execute_with_timeout(ast, input, state, env, timeout_ms)

      {:error, reasons} ->
        {:error, {:security_violation, reasons}}
    end
  end

  defp execute_with_timeout(ast, input, state, env, timeout_ms) do
    Helpers.execute_with_timeout(
      fn ->
        try do
          bindings = [input: input, state: state, env: env]
          result = CodeEvaluator.eval_ast(ast, bindings)

          {:ok, output, new_state} = normalize_result(result, state)
          {:ok, %{output: output, state: new_state}}
        rescue
          e -> {:error, EnvResolver.redact_text(Exception.message(e), env)}
        end
      end,
      timeout_ms
    )
  end

  defp extract_env(context) when is_map(context), do: Map.get(context, :env, %{}) || %{}
  defp extract_env(_context), do: %{}

  @impl true
  @spec undo(any(), Node.arguments(), Node.context(), keyword()) :: :ok | {:error, term()}
  def undo(value, arguments, context, options) do
    case Keyword.get(options, :undo_code) do
      nil ->
        :ok

      "" ->
        :ok

      undo_code ->
        %{input: input, state: state} = arguments
        env = extract_env(context)
        timeout_ms = Keyword.get(options, :timeout_ms, 5_000)

        case CodeEvaluator.validate(undo_code) do
          {:ok, ast} -> execute_undo(ast, input, state, env, value, timeout_ms)
          {:error, reasons} -> {:error, {:security_violation, reasons}}
        end
    end
  end

  @impl true
  defdelegate retry?(reason), to: Helpers, as: :timeout?

  @spec execute_undo(Macro.t(), any(), map(), map(), any(), pos_integer()) ::
          :ok | {:error, String.t()}
  defp execute_undo(ast, input, state, env, result, timeout_ms) do
    undo = fn ->
      try do
        CodeEvaluator.eval_ast(ast, input: input, state: state, env: env, result: result)
        {:ok, :undone}
      rescue
        error -> {:error, EnvResolver.redact_text(Exception.message(error), env)}
      end
    end

    with {:ok, :undone} <- Helpers.execute_with_timeout(undo, timeout_ms), do: :ok
  end

  defp normalize_result({output, new_state}, _old_state) when is_map(new_state) do
    {:ok, output, new_state}
  end

  defp normalize_result({output, _non_map}, old_state) do
    # Non-map state in tuple: ignore the state update, keep old state
    {:ok, output, old_state}
  end

  defp normalize_result(output, old_state) do
    {:ok, output, old_state}
  end
end
