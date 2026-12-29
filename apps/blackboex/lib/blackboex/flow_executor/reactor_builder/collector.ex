defmodule Blackboex.FlowExecutor.ReactorBuilder.Collector do
  @moduledoc """
  Reactor step that keeps the result of the branch that ran, in a flow with several end nodes.

  The last one has `final: true`, and fails when no branch produced a result.
  """

  use Reactor.Step

  @skipped %{output: :__branch_skipped__}

  @impl true
  @spec run(Reactor.inputs(), Reactor.context(), keyword()) :: {:ok, map()} | {:error, any()}
  def run(arguments, _context, options) do
    results = [arguments.previous | List.wrap(arguments[:current])]

    case Enum.find(results, &(not match?(%{output: :__branch_skipped__}, &1))) do
      nil when options != [] -> {:error, no_result()}
      nil -> {:ok, @skipped}
      result -> {:ok, result}
    end
  end

  defp no_result do
    "no branch produced a result — all end nodes were skipped. " <>
      "Check that the condition expression returns a valid branch index (0-based) " <>
      "matching the connected output ports."
  end
end
