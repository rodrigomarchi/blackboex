defmodule Blackboex.Usage.UsageQueries do
  @moduledoc """
  Query builders of what ran. `flow_runs/2` and `api_calls/2` give the same columns, so each
  question is one query for both.
  """

  import Ecto.Query

  alias Blackboex.Apis.Api
  alias Blackboex.Apis.InvocationLog
  alias Blackboex.FlowExecutions.FlowExecutionQueries
  alias Blackboex.Flows.Flow

  @top 10

  @spec flow_runs([Ecto.UUID.t()], DateTime.t()) :: Ecto.Query.t()
  def flow_runs(project_ids, since) do
    from e in FlowExecutionQueries.runs(),
      as: :run,
      join: f in Flow,
      on: f.id == e.flow_id,
      left_lateral_join: w in subquery(FlowExecutionQueries.wait_of_run()),
      on: true,
      where: f.project_id in ^project_ids and e.inserted_at >= ^since,
      select: %{
        id: f.id,
        project_id: f.project_id,
        name: f.name,
        slug: f.slug,
        at: e.inserted_at,
        # The hours until a person answers say nothing about how fast the flow is
        ms: type(fragment("CASE WHEN ? IS NULL THEN ? END", w.id, e.duration_ms), :integer),
        waited: not is_nil(w.id),
        failed: e.status == "failed"
      }
  end

  @spec api_calls([Ecto.UUID.t()], DateTime.t()) :: Ecto.Query.t()
  def api_calls(project_ids, since) do
    from l in InvocationLog,
      join: a in Api,
      on: a.id == l.api_id,
      where: a.project_id in ^project_ids and l.inserted_at >= ^since,
      select: %{
        id: a.id,
        project_id: a.project_id,
        name: a.name,
        slug: a.slug,
        at: l.inserted_at,
        ms: l.duration_ms,
        waited: false,
        failed: l.status_code >= 400
      }
  end

  @spec totals(Ecto.Query.t()) :: Ecto.Query.t()
  def totals(work) do
    from w in subquery(work),
      select: %{
        total: count(),
        failed: filter(count(), w.failed),
        waited: filter(count(), w.waited),
        average_ms: type(avg(w.ms), :float),
        slow_ms: type(fragment("PERCENTILE_CONT(0.95) WITHIN GROUP (ORDER BY ?)", w.ms), :float)
      }
  end

  @spec by_time(Ecto.Query.t(), :hour | :day) :: Ecto.Query.t()
  def by_time(work, :hour) do
    from w in subquery(work),
      group_by: fragment("date_trunc('hour', ?)", w.at),
      select: %{
        at: fragment("date_trunc('hour', ?)", w.at),
        total: count(),
        failed: filter(count(), w.failed)
      }
  end

  def by_time(work, :day) do
    from w in subquery(work),
      group_by: fragment("date_trunc('day', ?)", w.at),
      select: %{
        at: fragment("date_trunc('day', ?)", w.at),
        total: count(),
        failed: filter(count(), w.failed)
      }
  end

  @doc "The ones that worked the most."
  @spec top(Ecto.Query.t()) :: Ecto.Query.t()
  def top(work) do
    from w in subquery(work),
      group_by: [w.id, w.project_id, w.name, w.slug],
      order_by: [desc: count(), asc: w.name],
      limit: @top,
      select: %{
        id: w.id,
        project_id: w.project_id,
        name: w.name,
        slug: w.slug,
        total: count(),
        failed: filter(count(), w.failed),
        average_ms: type(avg(w.ms), :float)
      }
  end

  @spec daily_calls(DateTime.t(), [Ecto.UUID.t()]) :: Ecto.Query.t()
  def daily_calls(since, api_ids) do
    from l in InvocationLog,
      where: l.api_id in ^api_ids and l.inserted_at >= ^since,
      group_by: [l.api_id, fragment("?::date", l.inserted_at)],
      select: %{
        id: l.api_id,
        day: fragment("?::date", l.inserted_at),
        calls: count(),
        errors: filter(count(), l.status_code >= 400),
        ms: coalesce(sum(l.duration_ms), 0)
      }
  end
end
