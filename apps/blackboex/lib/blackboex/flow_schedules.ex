defmodule Blackboex.FlowSchedules do
  @moduledoc "The FlowSchedules context: flows that run by themselves."

  import Ecto.Query, only: [lock: 2, select: 3]

  alias Blackboex.Audit
  alias Blackboex.FlowExecutions.FlowExecution
  alias Blackboex.FlowExecutor
  alias Blackboex.Flows.Flow
  alias Blackboex.FlowSchedules.Cadence
  alias Blackboex.FlowSchedules.Cron
  alias Blackboex.FlowSchedules.FlowSchedule
  alias Blackboex.FlowSchedules.FlowScheduleQueries
  alias Blackboex.Repo

  @spec list_for_project(Ecto.UUID.t()) :: [FlowSchedule.t()]
  def list_for_project(project_id),
    do: project_id |> FlowScheduleQueries.for_project() |> Repo.all()

  @doc "The schedules of a project that run next, with their flow. The paused ones are not here."
  @spec upcoming(Ecto.UUID.t(), pos_integer()) :: [FlowSchedule.t()]
  def upcoming(project_id, count) do
    project_id
    |> FlowScheduleQueries.for_project()
    |> FlowScheduleQueries.live(count)
    |> Repo.all()
  end

  @spec list_for_flow(Ecto.UUID.t()) :: [FlowSchedule.t()]
  def list_for_flow(flow_id), do: flow_id |> FlowScheduleQueries.for_flow() |> Repo.all()

  @doc "A schedule of the project, with its flow."
  @spec get(Ecto.UUID.t(), String.t()) :: FlowSchedule.t() | nil
  def get(project_id, id) do
    with {:ok, id} <- Ecto.UUID.cast(id) do
      project_id
      |> FlowScheduleQueries.for_project()
      |> FlowScheduleQueries.by_id(id)
      |> Repo.one()
    else
      :error -> nil
    end
  end

  @spec change(FlowSchedule.t(), map()) :: Ecto.Changeset.t()
  defdelegate change(schedule, attrs), to: FlowSchedule, as: :changeset

  @spec create(Flow.t(), map()) :: {:ok, FlowSchedule.t()} | {:error, Ecto.Changeset.t()}
  def create(%Flow{} = flow, attrs),
    do: %FlowSchedule{flow_id: flow.id, flow: flow} |> change(attrs) |> Repo.insert()

  @spec update(FlowSchedule.t(), map()) :: {:ok, FlowSchedule.t()} | {:error, Ecto.Changeset.t()}
  def update(schedule, attrs) do
    changeset = change(schedule, attrs)
    result = Repo.update(changeset)

    case changeset.changes do
      %{enabled: true} -> Audit.record(result, "schedule.resumed")
      %{enabled: false} -> Audit.record(result, "schedule.paused")
      _others -> result
    end
  end

  @spec delete(FlowSchedule.t()) :: {:ok, FlowSchedule.t()} | {:error, Ecto.Changeset.t()}
  def delete(schedule), do: schedule |> Repo.delete() |> Audit.record("schedule.deleted")

  @doc "Runs the flow now, the way the schedule does it."
  @spec run_now(FlowSchedule.t()) :: {:ok, %{execution_id: Ecto.UUID.t()}} | {:error, term()}
  def run_now(schedule), do: run(schedule, DateTime.utc_now())

  @doc """
  Starts the flows whose time arrived. A run and the time of the next one are saved together, so
  a run is neither lost nor repeated. The runs missed while the server was down count as one.
  A schedule of a flow that is not active waits for its next time.
  """
  @spec run_due() :: :ok
  def run_due do
    due = FlowScheduleQueries.due(DateTime.utc_now())

    for id <- Repo.all(select(due, [s], s.id)) do
      {:ok, _schedule} = Repo.transact(fn -> run_locked(FlowScheduleQueries.by_id(due, id)) end)
    end

    :ok
  end

  @doc "The last executions of each schedule, newest first."
  @spec recent_runs([FlowSchedule.t()], pos_integer()) :: %{Ecto.UUID.t() => [FlowExecution.t()]}
  def recent_runs(schedules, limit) do
    schedules
    |> Enum.map(& &1.id)
    |> FlowScheduleQueries.recent_runs(limit)
    |> Repo.all()
    |> Enum.group_by(& &1.schedule_id)
  end

  @spec cadence(FlowSchedule.t()) :: Cadence.t()
  def cadence(schedule), do: Cadence.from_cron(schedule.cron)

  defdelegate parse_cron(cron), to: Cron, as: :parse
  defdelegate runs(expression, timezone, from, opts), to: Cron
  defdelegate on?(expression, date), to: Cron
  defdelegate to_local(times, timezone), to: Cron
  defdelegate timezones(), to: Cron
  defdelegate timezone?(name), to: Cron

  # ── Private ──────────────────────────────────────────────────

  defp run_locked(query) do
    case query |> lock("FOR UPDATE SKIP LOCKED") |> Repo.one() do
      nil ->
        {:ok, nil}

      schedule ->
        schedule = Repo.preload(schedule, :flow)

        with {:ok, _run} <- run_if_active(schedule),
             do: schedule |> FlowSchedule.advance() |> Repo.update()
    end
  end

  defp run_if_active(%{flow: %{status: "active"}} = schedule),
    do: run(schedule, schedule.next_run_at)

  defp run_if_active(_schedule), do: {:ok, nil}

  defp run(%{flow: flow} = schedule, time) do
    input = Map.put(schedule.input, "scheduled_at", DateTime.to_iso8601(time))
    FlowExecutor.execute_async(flow, input, %{schedule_id: schedule.id})
  end
end
