defmodule Blackboex.FlowExecutor.Nodes.SubFlow do
  @moduledoc """
  Runs another flow and returns its output.

  That flow has its own execution, linked to this node. So it can wait for a webhook, and after
  a deploy this node finds it again and does not start another one.
  """

  @behaviour Blackboex.FlowExecutor.Node

  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.FlowExecutor.CodeEvaluator
  alias Blackboex.FlowExecutor.Node
  alias Blackboex.FlowExecutor.Nodes.Helpers

  @max_depth 5

  @impl true
  @spec run(Node.arguments(), Node.context(), keyword()) ::
          {:ok, map()} | {:error, String.t()} | {:wait, map()}
  def run(_arguments, %{depth: depth}, _options) when depth >= @max_depth,
    do: {:error, "sub-flow depth limit exceeded (max #{@max_depth})"}

  def run(%{input: input, state: state}, context, options) do
    timeout_ms = Keyword.get(options, :timeout_ms, 30_000)

    with {:ok, flow} <- load_flow(context[:organization_id], Keyword.fetch!(options, :flow_id)),
         {:ok, payload} <- build_payload(Keyword.get(options, :input_mapping, %{}), input, state) do
      child = FlowExecutions.child(flow, payload, context.execution_id, context.node_id)

      fn -> FlowExecutor.execute(child.id) end
      |> Helpers.execute_with_timeout(timeout_ms)
      |> to_result(child.id, state)
    end
  end

  # ── Private ──────────────────────────────────────────────────

  defp to_result({:ok, %{output: output}}, _child_id, state),
    do: {:ok, %{output: output, state: Map.put(state, "sub_flow_result", output)}}

  # It waits for an event, or another process is running it. When it ends, this node runs again
  defp to_result({:ok, outcome}, _child_id, _state),
    do: {:wait, %{event_type: outcome[:event_type]}}

  defp to_result({:error, %{error: message}}, _child_id, _state), do: {:error, message}

  defp to_result({:error, timed_out}, child_id, _state) do
    FlowExecutions.cancel(child_id, timed_out)
    {:error, timed_out}
  end

  @spec load_flow(String.t() | nil, String.t()) ::
          {:ok, Blackboex.Flows.Flow.t()} | {:error, String.t()}
  defp load_flow(organization_id, flow_id)
       when is_binary(organization_id) and is_binary(flow_id) and flow_id != "" do
    case Blackboex.Flows.get_flow(organization_id, flow_id) do
      nil -> {:error, "sub-flow not found: #{flow_id}"}
      flow -> {:ok, flow}
    end
  end

  defp load_flow(nil, _flow_id), do: {:error, "sub-flow: organization_id not in context"}
  defp load_flow(_org_id, _flow_id), do: {:error, "sub-flow: flow_id is required"}

  @spec build_payload(map(), any(), map()) :: {:ok, any()} | {:error, String.t()}
  defp build_payload(input_mapping, input, _state) when map_size(input_mapping) == 0 do
    {:ok, input}
  end

  defp build_payload(input_mapping, input, state) do
    payload =
      Enum.reduce(input_mapping, %{}, fn {key, expression}, acc ->
        Map.put(acc, key, CodeEvaluator.eval!(expression, input: input, state: state))
      end)

    {:ok, payload}
  rescue
    e -> {:error, "input_mapping evaluation failed: #{Exception.message(e)}"}
  end
end
