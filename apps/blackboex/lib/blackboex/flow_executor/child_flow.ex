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
  # A flow can have AI steps, and each call to a model can take 3 minutes. To stop one loses what it cost
  @timeout_ms :timer.minutes(10)

  @doc "How long a flow can take inside another one, when the step does not say."
  @spec timeout_ms() :: pos_integer()
  def timeout_ms, do: @timeout_ms

  @spec run(Flow.t(), term(), Node.context(), String.t(), pos_integer()) ::
          {:ok, term()} | {:error, String.t()} | {:wait, map()}
  def run(_flow, _payload, %{depth: depth}, _key, _timeout_ms) when depth >= @max_depth,
    do: {:error, "There are more than #{@max_depth} flows inside one another"}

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
