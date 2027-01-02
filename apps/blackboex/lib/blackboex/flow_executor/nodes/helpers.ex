defmodule Blackboex.FlowExecutor.Nodes.Helpers do
  @moduledoc "Shared helpers for flow executor node steps."

  alias Blackboex.Duration

  @longest_shown 80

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
      nil -> {:error, "Stopped after #{Duration.words(timeout_ms)}, the time limit of the step"}
    end
  end

  @doc "Whether an error comes from `execute_with_timeout/2`."
  @spec timeout?(term()) :: boolean()
  def timeout?("Stopped after " <> _rest), do: true
  def timeout?(_reason), do: false

  @doc "What some code of the step gave, for the message of an error."
  @spec shown(term()) :: String.t()
  def shown(nil), do: "nothing"

  def shown(value) do
    case Jason.encode(value) do
      {:ok, json} -> shorten(json)
      {:error, _reason} -> value |> inspect() |> shorten()
    end
  end

  defp shorten(text) do
    if String.length(text) > @longest_shown,
      do: String.slice(text, 0, @longest_shown) <> "…",
      else: text
  end
end
