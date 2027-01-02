defmodule BlackboexWeb.FlowExecutionJSON do
  @moduledoc """
  JSON rendering for flow executions.
  """

  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutions.FlowExecution
  alias Blackboex.FlowExecutions.NodeExecution
  alias Blackboex.Flows.Flow

  @spec show(Flow.t(), FlowExecution.t()) :: map()
  def show(flow, execution) do
    # The output is what the flow answers. What each step did can have secrets of the project
    hidden = FlowExecutions.hide_secrets(execution)
    data = execution_detail(%{hidden | output: execution.output})
    %{data: Map.merge(data, waits_for(flow, execution))}
  end

  # Who started a flow that answers at once finds here where to send the event
  defp waits_for(flow, %{status: "halted", node_executions: nodes, id: id}) when is_list(nodes) do
    case Enum.find(nodes, &(&1.status == "halted" and &1.node_type == "webhook_wait")) do
      nil -> %{}
      node -> %{resume_url: FlowExecutions.resume_url(flow, id, node.wait_event_type)}
    end
  end

  defp waits_for(_flow, _execution), do: %{}

  defp execution_detail(%FlowExecution{} = exec) do
    %{
      id: exec.id,
      flow_id: exec.flow_id,
      status: exec.status,
      input: exec.input,
      output: exec.output,
      error: exec.error,
      duration_ms: exec.duration_ms,
      inserted_at: exec.inserted_at,
      started_at: exec.started_at,
      finished_at: exec.finished_at,
      node_executions: render_node_executions(exec)
    }
  end

  defp render_node_executions(%{node_executions: %Ecto.Association.NotLoaded{}}), do: []

  defp render_node_executions(%{node_executions: nodes}) do
    Enum.map(nodes, &node_execution/1)
  end

  defp node_execution(%NodeExecution{} = ne) do
    %{
      id: ne.id,
      node_id: ne.node_id,
      node_type: ne.node_type,
      status: ne.status,
      output: ne.output,
      error: ne.error,
      duration_ms: ne.duration_ms,
      started_at: ne.started_at,
      finished_at: ne.finished_at
    }
  end
end
