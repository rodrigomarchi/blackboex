defmodule Blackboex.FlowExecutor.Nodes.WebhookWait do
  @moduledoc """
  Stops the flow until a webhook with its `event_type` arrives.

  The next node gets the payload of the webhook as `input`. When it does not arrive in time,
  the next node gets `%{"timed_out" => true}`. The state is kept.
  """

  @behaviour Blackboex.FlowExecutor.Node

  alias Blackboex.FlowExecutor.Node

  @impl true
  @spec run(Node.arguments(), Node.context(), keyword()) :: {:wait, map()}
  def run(_arguments, _context, options) do
    {:wait,
     %{
       event_type: Keyword.fetch!(options, :event_type),
       timeout_ms: Keyword.fetch!(options, :timeout_ms)
     }}
  end
end
