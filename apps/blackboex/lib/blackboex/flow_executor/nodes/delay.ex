defmodule Blackboex.FlowExecutor.Nodes.Delay do
  @moduledoc "Delay node — pauses execution for a configured duration."
  @behaviour Blackboex.FlowExecutor.Node
  alias Blackboex.FlowExecutor.Node

  @longest_ms 300_000

  @doc "The longest time that it waits, in milliseconds."
  @spec longest_ms() :: pos_integer()
  def longest_ms, do: @longest_ms

  @impl true
  @spec run(Node.arguments(), Node.context(), keyword()) :: {:ok, map()}
  def run(%{input: input, state: state}, _context, options) do
    duration_ms = options |> Keyword.fetch!(:duration_ms) |> max(0) |> min(@longest_ms)
    Process.sleep(duration_ms)
    {:ok, %{output: input, state: Map.put(state, "delayed_ms", duration_ms)}}
  end
end
