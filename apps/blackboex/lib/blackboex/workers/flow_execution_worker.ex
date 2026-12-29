defmodule Blackboex.Workers.FlowExecutionWorker do
  @moduledoc """
  Oban worker for async flow execution.
  Loads the FlowExecution record and flow, then runs the executor.
  """

  use Oban.Worker, queue: :flows, max_attempts: 3

  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.Flows

  require Logger

  @impl Oban.Worker
  @spec perform(Oban.Job.t()) :: :ok | {:error, any()}
  def perform(%Oban.Job{args: %{"execution_id" => execution_id, "flow_id" => flow_id}}) do
    with {:execution, execution} when not is_nil(execution) <-
           {:execution, FlowExecutions.get_execution(execution_id)},
         {:flow, flow} when not is_nil(flow) <-
           {:flow, Blackboex.Repo.get(Flows.Flow, flow_id)} do
      # A repeated job must not run the steps again. A halted flow continues by its webhook.
      if execution.status in ["completed", "failed", "halted"] do
        :ok
      else
        execute(flow, execution)
      end
    else
      {:execution, nil} ->
        Logger.error("FlowExecutionWorker: execution #{execution_id} not found")
        {:error, "execution not found"}

      {:flow, nil} ->
        execution = FlowExecutions.get_execution(execution_id)
        if execution, do: FlowExecutions.fail_execution(execution, "flow not found")
        {:error, "flow not found"}
    end
  end

  defp execute(flow, execution) do
    case FlowExecutor.execute(flow, execution.input, execution.id) do
      {:ok, _outcome} -> :ok
      {:error, %{error: message}} -> {:error, message}
    end
  end
end
