defmodule Blackboex.FlowExecutor.ChildFlow do
  @moduledoc """
  Runs a flow from a node of another flow.

  That flow has its own execution, linked to the node by `key`. So it can wait for a webhook or
  a person, and after a deploy the node finds it again and does not start another one.
  """

  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.FlowExecutor.Node
  alias Blackboex.FlowExecutor.Nodes.Helpers
  alias Blackboex.Flows.Flow

  @max_depth 5

  @spec run(Flow.t(), term(), Node.context(), String.t(), pos_integer()) ::
          {:ok, term()} | {:error, String.t()} | {:wait, map()}
  def run(_flow, _payload, %{depth: depth}, _key, _timeout_ms) when depth >= @max_depth,
    do: {:error, "sub-flow depth limit exceeded (max #{@max_depth})"}

  def run(%Flow{} = flow, payload, context, key, timeout_ms) do
    child = FlowExecutions.child(flow, payload, context.execution_id, key)

    case Helpers.execute_with_timeout(fn -> FlowExecutor.execute(child.id) end, timeout_ms) do
      {:ok, %{output: output}} ->
        {:ok, output}

      # It waits, or another process is running it. When it ends, the node runs again
      {:ok, outcome} ->
        {:wait, %{event_type: outcome[:event_type], waits_on: [child.id]}}

      {:error, %{error: message}} ->
        {:error, message}

      {:error, timed_out} ->
        FlowExecutions.cancel(child.id, timed_out)
        {:error, timed_out}
    end
  end
end
