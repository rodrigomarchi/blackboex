defmodule Blackboex.FlowExecutor.Nodes.SubFlow do
  @moduledoc """
  Runs another flow and returns its output. See `Blackboex.FlowExecutor.ChildFlow`.
  """

  @behaviour Blackboex.FlowExecutor.Node

  alias Blackboex.FlowExecutor.ChildFlow
  alias Blackboex.FlowExecutor.CodeEvaluator
  alias Blackboex.FlowExecutor.Node

  @impl true
  @spec run(Node.arguments(), Node.context(), keyword()) ::
          {:ok, map()} | {:error, String.t()} | {:wait, map()}
  def run(%{input: input, state: state}, context, options) do
    timeout_ms = Keyword.get(options, :timeout_ms, ChildFlow.timeout_ms())

    with {:ok, flow} <- load_flow(context.project_id, Keyword.fetch!(options, :flow_id)),
         {:ok, payload} <- build_payload(Keyword.get(options, :input_mapping, %{}), input, state),
         {:ok, output} <- run_flow(flow, payload, context, timeout_ms),
         do: {:ok, %{output: output, state: Map.put(state, "sub_flow_result", output)}}
  end

  # ── Private ──────────────────────────────────────────────────

  @spec load_flow(Ecto.UUID.t(), String.t()) ::
          {:ok, Blackboex.Flows.Flow.t()} | {:error, String.t()}
  defp load_flow(_project_id, ""), do: {:error, "Choose the flow that this step runs"}

  defp load_flow(project_id, flow_id) do
    case Blackboex.Flows.get_project_flow(project_id, flow_id) do
      nil -> {:error, "The flow that this step runs does not exist"}
      flow -> {:ok, flow}
    end
  end

  # Its message is about its own steps and its own input, so it says which flow
  defp run_flow(flow, payload, context, timeout_ms) do
    with {:error, message} <- ChildFlow.run(flow, payload, context, context.node_id, timeout_ms),
         do: {:error, "The flow “#{flow.name}” failed: #{message}"}
  end

  @spec build_payload(map(), any(), map()) :: {:ok, any()} | {:error, String.t()}
  defp build_payload(input_mapping, input, _state) when map_size(input_mapping) == 0 do
    {:ok, input}
  end

  defp build_payload(input_mapping, input, state) do
    Enum.reduce_while(input_mapping, {:ok, %{}}, fn {field, expression}, {:ok, payload} ->
      case field_value(expression, input, state) do
        {:ok, value} -> {:cont, {:ok, Map.put(payload, field, value)}}
        {:error, reason} -> {:halt, {:error, "The value of “#{field}” failed: #{reason}"}}
      end
    end)
  end

  defp field_value(expression, input, state) do
    {:ok, CodeEvaluator.eval!(expression, input: input, state: state)}
  rescue
    e -> {:error, Exception.message(e)}
  end
end
