defmodule Blackboex.FlowSchedules.FlowScheduleQueries do
  @moduledoc "Query builders of `Blackboex.FlowSchedules`."

  import Ecto.Query

  alias Blackboex.FlowExecutions.FlowExecution
  alias Blackboex.FlowSchedules.FlowSchedule

  @doc "Schedules with their flow, the ones that run next first."
  @spec for_project(Ecto.UUID.t()) :: Ecto.Query.t()
  def for_project(project_id), do: where(with_flow(), [_s, f], f.project_id == ^project_id)

  @spec for_flow(Ecto.UUID.t()) :: Ecto.Query.t()
  def for_flow(flow_id), do: where(with_flow(), [_s, f], f.id == ^flow_id)

  @doc "Only the ones that will run."
  @spec live(Ecto.Query.t(), pos_integer()) :: Ecto.Query.t()
  def live(query, count) do
    from [s, f] in query,
      where: s.enabled and f.status == "active" and not is_nil(s.next_run_at),
      limit: ^count
  end

  @spec by_id(Ecto.Query.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_id(query, id), do: where(query, [s], s.id == ^id)

  @doc "Schedules whose time arrived."
  @spec due(DateTime.t()) :: Ecto.Query.t()
  def due(now), do: from(s in FlowSchedule, where: s.next_run_at <= ^now, order_by: s.next_run_at)

  @doc "The last executions of each schedule, newest first."
  @spec recent_runs([Ecto.UUID.t()], pos_integer()) :: Ecto.Query.t()
  def recent_runs(schedule_ids, limit) do
    ranked =
      from e in FlowExecution,
        where: e.schedule_id in ^schedule_ids,
        windows: [w: [partition_by: e.schedule_id, order_by: [desc: e.inserted_at, desc: e.id]]],
        select: %{id: e.id, position: over(row_number(), :w)}

    from e in FlowExecution,
      join: r in subquery(ranked),
      on: r.id == e.id and r.position <= ^limit,
      order_by: r.position
  end

  defp with_flow do
    from s in FlowSchedule,
      join: f in assoc(s, :flow),
      preload: [flow: {f, :error_flow}],
      order_by: [asc_nulls_last: s.next_run_at, asc: f.name, asc: s.id]
  end
end
