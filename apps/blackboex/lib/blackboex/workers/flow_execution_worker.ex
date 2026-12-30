defmodule Blackboex.Workers.FlowExecutionWorker do
  @moduledoc """
  Oban worker that runs flows in the background. It has three kinds of job:

  - with an `execution_id`: runs that execution
  - with a `timed_out_node` too: the event did not arrive in time, so the flow continues
  - with no args, each minute: continues the executions that a deploy or a crash interrupted,
    closes the approvals whose time ended, and starts the flows whose scheduled time arrived
  """

  # A job that runs does not count: after a crash it stays in this state for an hour
  use Oban.Worker,
    queue: :flows,
    max_attempts: 3,
    unique: [period: :infinity, states: [:available, :scheduled, :retryable]]

  alias Blackboex.Approvals
  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutions.NodeExecution
  alias Blackboex.FlowExecutor
  alias Blackboex.FlowSchedules

  @spec enqueue(Ecto.UUID.t()) :: {:ok, Oban.Job.t()} | {:error, Ecto.Changeset.t()}
  def enqueue(execution_id), do: %{execution_id: execution_id} |> new() |> Oban.insert()

  @spec schedule_timeout(NodeExecution.t(), pos_integer()) :: Oban.Job.t()
  def schedule_timeout(%NodeExecution{} = node, timeout_ms) do
    %{execution_id: node.flow_execution_id, timed_out_node: node.node_id}
    |> new(scheduled_at: DateTime.add(DateTime.utc_now(), timeout_ms, :millisecond))
    |> Oban.insert!()
  end

  @impl Oban.Worker
  @spec perform(Oban.Job.t()) :: :ok | {:cancel, String.t()}
  def perform(%Oban.Job{args: %{"execution_id" => id, "timed_out_node" => node_id}}) do
    case FlowExecutions.resume(id, {:node, node_id}, %{"timed_out" => true}) do
      :ok -> execute(id)
      {:error, :not_waiting} -> :ok
    end
  end

  def perform(%Oban.Job{args: %{"execution_id" => id}}), do: execute(id)

  def perform(%Oban.Job{args: args}) when args == %{} do
    :ok = FlowExecutor.recover_interrupted()
    :ok = Approvals.expire_due()
    FlowSchedules.run_due()
  end

  # A flow that failed is not a job to try again
  defp execute(id) do
    case FlowExecutor.execute(id) do
      {:ok, _outcome} -> :ok
      {:error, %{error: message}} -> {:cancel, message}
    end
  end
end
