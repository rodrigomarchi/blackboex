defmodule Blackboex.FlowExecutor.Nodes.TimeoutRetry do
  @moduledoc "Runs the code of a node again when it timed out, and waits longer each time."

  @spec compensate(any(), Reactor.inputs(), Reactor.context(), keyword()) :: :ok | :retry
  def compensate(%ErlangError{original: :timeout}, _arguments, _context, _options), do: :retry
  def compensate("execution timed out" <> _rest, _arguments, _context, _options), do: :retry
  def compensate(_reason, _arguments, _context, _options), do: :ok

  @spec backoff(any(), Reactor.inputs(), Reactor.context(), keyword()) :: non_neg_integer()
  def backoff(_reason, _arguments, context, _options),
    do: min(500 * Integer.pow(2, Map.get(context, :current_try, 0)), 10_000)
end
