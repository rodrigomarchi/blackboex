defmodule Blackboex.FlowExecutor.Nodes.Delay do
  @moduledoc "Delay node — pauses execution for a configured duration."
  @behaviour Blackboex.FlowExecutor.Node
  alias Blackboex.FlowExecutor.Node

  @max_allowed_duration_ms 300_000

  @impl true
  @spec run(Node.arguments(), Node.context(), keyword()) :: {:ok, map()}
  def run(arguments, _context, options) do
    %{input: input, state: state} = arguments

    duration_ms = Keyword.fetch!(options, :duration_ms)
    max_duration_ms = Keyword.get(options, :max_duration_ms, 60_000)
    absolute_max_ms = Keyword.get(options, :absolute_max_ms, @max_allowed_duration_ms)

    actual_duration =
      duration_ms
      |> min(max_duration_ms)
      |> min(absolute_max_ms)
      |> max(0)

    Process.sleep(actual_duration)

    new_state = Map.put(state, "delayed_ms", actual_duration)
    {:ok, %{output: input, state: new_state}}
  end
end
