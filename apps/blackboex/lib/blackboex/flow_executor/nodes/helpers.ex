defmodule Blackboex.FlowExecutor.Nodes.Helpers do
  @moduledoc "Shared helpers for flow executor node steps."

  @doc """
  Executes a zero-arity function in a supervised Task with a timeout.

  The function must return `{:ok, result}` or `{:error, reason}`. If the task
  exceeds `timeout_ms` milliseconds it is killed and an error tuple is returned.
  """
  @spec execute_with_timeout((-> {:ok, any()} | {:error, any()}), pos_integer()) ::
          {:ok, any()} | {:error, any()}
  def execute_with_timeout(fun, timeout_ms) when is_function(fun, 0) and is_integer(timeout_ms) do
    task = Task.async(fun)

    case Task.yield(task, timeout_ms) || Task.shutdown(task, :brutal_kill) do
      {:ok, result} -> result
      nil -> {:error, "execution timed out after #{timeout_ms}ms"}
    end
  end

  @doc "Whether an error comes from `execute_with_timeout/2`."
  @spec timeout?(term()) :: boolean()
  def timeout?("execution timed out" <> _rest), do: true
  def timeout?(_reason), do: false
end
