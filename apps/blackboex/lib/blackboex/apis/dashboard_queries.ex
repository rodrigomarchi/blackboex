defmodule Blackboex.Apis.DashboardQueries do
  @moduledoc """
  Aggregated queries for the dashboard.

  The dashboards read a list of projects: one for the dashboard of a project, and the ones that
  the person can enter for the dashboard of an organization.
  """

  import Ecto.Query, warn: false

  alias Blackboex.Apis.{Api, ApiKey, InvocationLog}
  alias Blackboex.FlowExecutions.FlowExecutionQueries
  alias Blackboex.Flows.Flow
  alias Blackboex.LLM.Usage, as: LlmUsage
  alias Blackboex.Repo
  alias Blackboex.SearchPattern

  @type api_stats :: %{
          api: Api.t(),
          calls_24h: non_neg_integer(),
          errors_24h: non_neg_integer(),
          avg_latency: float() | nil
        }

  @spec list_apis_with_stats(Ecto.UUID.t(), keyword()) :: [api_stats()]
  def list_apis_with_stats(project_id, opts \\ []) do
    since = DateTime.add(DateTime.utc_now(), -86_400)
    limit = Keyword.get(opts, :limit, 50)

    [project_id]
    |> scoped_query(Api)
    |> maybe_search(opts[:search])
    |> join(:left, [a], l in InvocationLog, on: l.api_id == a.id and l.inserted_at >= ^since)
    |> group_by([a, l], a.id)
    |> select([a, l], %{
      api: a,
      calls_24h: count(l.id),
      errors_24h: filter(count(l.id), l.status_code >= 400),
      avg_latency: avg(l.duration_ms)
    })
    |> order_by([a], desc: a.inserted_at)
    |> limit(^limit)
    |> Repo.all()
    |> Enum.map(fn row -> %{row | avg_latency: normalize_latency(row.avg_latency)} end)
  end

  @type project_ids :: [Ecto.UUID.t()]

  @doc """
  Aggregated overview metrics of the projects.

  Returns total counts (APIs, flows, API keys), 24h invocation/error counts,
  and the 10 most recent invocations with the API name.
  """
  @spec overview_summary(project_ids()) :: %{
          total_apis: non_neg_integer(),
          total_flows: non_neg_integer(),
          total_api_keys: non_neg_integer(),
          invocations_24h: non_neg_integer(),
          errors_24h: non_neg_integer(),
          recent_activity: [
            %{
              id: Ecto.UUID.t(),
              api_name: String.t(),
              method: String.t(),
              path: String.t(),
              status_code: integer(),
              duration_ms: integer() | nil,
              inserted_at: DateTime.t()
            }
          ]
        }
  def overview_summary(project_ids) do
    since = DateTime.add(DateTime.utc_now(), -86_400)

    total_apis = project_ids |> scoped_query(Api) |> Repo.aggregate(:count, :id)
    total_flows = project_ids |> scoped_query(Flow) |> Repo.aggregate(:count, :id)
    total_api_keys = project_ids |> scoped_query(ApiKey) |> Repo.aggregate(:count, :id)

    %{invocations_24h: invocations_24h, errors_24h: errors_24h} =
      project_ids
      |> scoped_invocations()
      |> where([l], l.inserted_at >= ^since)
      |> select([l], %{
        invocations_24h: count(l.id),
        errors_24h: filter(count(l.id), l.status_code >= 400)
      })
      |> Repo.one()
      |> Kernel.||(%{invocations_24h: 0, errors_24h: 0})

    recent_activity = recent_activity(project_ids)

    %{
      total_apis: total_apis,
      total_flows: total_flows,
      total_api_keys: total_api_keys,
      invocations_24h: invocations_24h,
      errors_24h: errors_24h,
      recent_activity: recent_activity
    }
  end

  defp scoped_query(project_ids, schema) do
    from(r in schema, where: r.project_id in ^project_ids)
  end

  defp scoped_invocations(project_ids) do
    from(l in InvocationLog,
      join: a in Api,
      on: l.api_id == a.id and a.project_id in ^project_ids
    )
  end

  defp recent_activity(project_ids) do
    project_ids
    |> scoped_invocations()
    |> order_by([l], desc: l.inserted_at)
    |> limit(10)
    |> select([l, a], %{
      id: l.id,
      api_name: a.name,
      method: l.method,
      path: l.path,
      status_code: l.status_code,
      duration_ms: l.duration_ms,
      inserted_at: l.inserted_at
    })
    |> Repo.all()
  end

  @doc """
  Aggregated flow execution metrics of the projects.

  The period is `"24h" | "7d" | "30d"`. Returns total flow count, execution counts
  bucketed by status, error rate, average duration, and the top 10 flows
  by execution count.
  """
  @spec flow_metrics(project_ids(), String.t()) :: %{
          total_flows: non_neg_integer(),
          executions_total: non_neg_integer(),
          executions_success: non_neg_integer(),
          executions_error: non_neg_integer(),
          executions_pending: non_neg_integer(),
          error_rate: float(),
          avg_duration_ms: float() | nil,
          top_flows: [
            %{
              flow_id: Ecto.UUID.t(),
              flow_name: String.t(),
              executions: non_neg_integer(),
              error_rate: float(),
              avg_duration_ms: float() | nil
            }
          ]
        }
  def flow_metrics(project_ids, period \\ "24h") do
    start_dt = period_start_dt(period)

    total_flows = project_ids |> scoped_query(Flow) |> Repo.aggregate(:count, :id)

    stats =
      project_ids
      |> scoped_executions()
      |> where([e], e.inserted_at >= ^start_dt)
      |> select([e], %{
        total: count(e.id),
        success: filter(count(e.id), e.status == "completed"),
        error: filter(count(e.id), e.status == "failed"),
        pending:
          filter(
            count(e.id),
            e.status == "pending" or e.status == "running" or e.status == "halted"
          ),
        avg_duration: avg(e.duration_ms)
      })
      |> Repo.one()

    error_rate =
      if stats.total > 0,
        do: Float.round(stats.error / stats.total * 100, 1),
        else: 0.0

    top_flows = top_flows(project_ids, start_dt)

    %{
      total_flows: total_flows,
      executions_total: stats.total,
      executions_success: stats.success,
      executions_error: stats.error,
      executions_pending: stats.pending,
      error_rate: error_rate,
      avg_duration_ms: normalize_latency(stats.avg_duration),
      top_flows: top_flows
    }
  end

  defp scoped_executions(project_ids) do
    from(e in FlowExecutionQueries.runs(), where: e.project_id in ^project_ids)
  end

  defp top_flows(project_ids, start_dt) do
    project_ids
    |> scoped_executions()
    |> join(:inner, [e], f in Flow, on: e.flow_id == f.id)
    |> where([e], e.inserted_at >= ^start_dt)
    |> group_by([e, f], [f.id, f.name])
    |> select([e, f], %{
      flow_id: f.id,
      flow_name: f.name,
      executions: count(e.id),
      failed: filter(count(e.id), e.status == "failed"),
      total: count(e.id),
      avg_duration: avg(e.duration_ms)
    })
    |> order_by([e], desc: count(e.id))
    |> limit(10)
    |> Repo.all()
    |> Enum.map(fn row ->
      rate = if row.total > 0, do: Float.round(row.failed / row.total * 100, 1), else: 0.0

      %{
        flow_id: row.flow_id,
        flow_name: row.flow_name,
        executions: row.executions,
        error_rate: rate,
        avg_duration_ms: normalize_latency(row.avg_duration)
      }
    end)
  end

  defp period_start_dt(period) do
    days = period_to_days(period)
    DateTime.add(DateTime.utc_now(), -days * 86_400)
  end

  @doc """
  Aggregated API invocation metrics of the projects in the period.

  `period` is `"24h" | "7d" | "30d"`.

  Returns invocation totals/success/error counts, error rate, average and p95
  latency, and the top 10 APIs by invocation count for the window.
  """
  @spec api_metrics(project_ids(), String.t()) :: %{
          invocations_total: non_neg_integer(),
          invocations_success: non_neg_integer(),
          invocations_error: non_neg_integer(),
          error_rate: float(),
          avg_latency_ms: float() | nil,
          p95_latency_ms: float() | nil,
          top_apis: [
            %{
              api_id: Ecto.UUID.t(),
              api_name: String.t(),
              invocations: non_neg_integer(),
              error_rate: float(),
              avg_latency_ms: float() | nil
            }
          ]
        }
  def api_metrics(project_ids, period \\ "24h") do
    since = period_start_dt(period)

    totals =
      project_ids
      |> scoped_invocations()
      |> where([l], l.inserted_at >= ^since)
      |> select([l], %{
        total: count(l.id),
        success: filter(count(l.id), l.status_code >= 200 and l.status_code < 400),
        errors: filter(count(l.id), l.status_code >= 400),
        avg_latency: avg(l.duration_ms),
        p95_latency: fragment("PERCENTILE_CONT(0.95) WITHIN GROUP (ORDER BY ?)", l.duration_ms)
      })
      |> Repo.one()

    error_rate =
      if totals.total > 0,
        do: Float.round(totals.errors / totals.total * 100, 1),
        else: 0.0

    %{
      invocations_total: totals.total,
      invocations_success: totals.success,
      invocations_error: totals.errors,
      error_rate: error_rate,
      avg_latency_ms: normalize_latency(totals.avg_latency),
      p95_latency_ms: normalize_latency(totals.p95_latency),
      top_apis: top_apis(project_ids, since)
    }
  end

  defp top_apis(project_ids, since) do
    project_ids
    |> scoped_invocations()
    |> where([l], l.inserted_at >= ^since)
    |> group_by([l, a], [a.id, a.name])
    |> order_by([l], desc: count(l.id))
    |> limit(10)
    |> select([l, a], %{
      api_id: a.id,
      api_name: a.name,
      invocations: count(l.id),
      errors: filter(count(l.id), l.status_code >= 400),
      avg_latency: avg(l.duration_ms)
    })
    |> Repo.all()
    |> Enum.map(&format_top_api/1)
  end

  defp format_top_api(row) do
    rate =
      if row.invocations > 0,
        do: Float.round(row.errors / row.invocations * 100, 1),
        else: 0.0

    %{
      api_id: row.api_id,
      api_name: row.api_name,
      invocations: row.invocations,
      error_rate: rate,
      avg_latency_ms: normalize_latency(row.avg_latency)
    }
  end

  defp period_to_days("24h"), do: 1
  defp period_to_days("7d"), do: 7
  defp period_to_days("30d"), do: 30
  defp period_to_days(_), do: 30

  defp maybe_search(queryable, nil), do: queryable
  defp maybe_search(queryable, ""), do: queryable

  defp maybe_search(queryable, search) when is_binary(search) do
    pattern = SearchPattern.contains(search)
    where(queryable, [a], ilike(a.name, ^pattern) or ilike(a.description, ^pattern))
  end

  defp normalize_latency(nil), do: nil
  defp normalize_latency(%Decimal{} = d), do: Decimal.to_float(d) |> Float.round(1)
  defp normalize_latency(f) when is_float(f), do: Float.round(f, 1)
  defp normalize_latency(i) when is_integer(i), do: i * 1.0

  @doc """
  Aggregated LLM usage metrics of the projects over the given period.

  Returns total generations, input/output tokens, estimated cost (cents), and
  a top-10 by-model breakdown sorted by total tokens (input + output) desc.
  """
  @spec llm_metrics(project_ids(), String.t()) :: %{
          total_generations: non_neg_integer(),
          total_tokens_input: non_neg_integer(),
          total_tokens_output: non_neg_integer(),
          estimated_cost_cents: non_neg_integer(),
          by_model: [
            %{
              model: String.t(),
              generations: non_neg_integer(),
              tokens: non_neg_integer(),
              cost_cents: non_neg_integer()
            }
          ]
        }
  def llm_metrics(project_ids, period \\ "30d") do
    start_dt = period_start_dt(period)

    totals =
      project_ids
      |> scoped_query(LlmUsage)
      |> where([u], u.inserted_at >= ^start_dt)
      |> select([u], %{
        total_generations: count(u.id),
        total_tokens_input: sum(u.input_tokens),
        total_tokens_output: sum(u.output_tokens),
        estimated_cost_cents: sum(u.cost_cents)
      })
      |> Repo.one()

    by_model =
      project_ids
      |> scoped_query(LlmUsage)
      |> where([u], u.inserted_at >= ^start_dt)
      |> group_by([u], u.model)
      |> select([u], %{
        model: u.model,
        generations: count(u.id),
        tokens: sum(u.input_tokens) + sum(u.output_tokens),
        cost_cents: sum(u.cost_cents)
      })
      |> order_by([u], desc: sum(u.input_tokens) + sum(u.output_tokens))
      |> limit(10)
      |> Repo.all()
      |> Enum.map(fn row ->
        %{
          model: row.model,
          generations: row.generations || 0,
          tokens: row.tokens || 0,
          cost_cents: row.cost_cents || 0
        }
      end)

    %{
      total_generations: totals.total_generations || 0,
      total_tokens_input: totals.total_tokens_input || 0,
      total_tokens_output: totals.total_tokens_output || 0,
      estimated_cost_cents: totals.estimated_cost_cents || 0,
      by_model: by_model
    }
  end

  @doc """
  Per-day LLM usage time series of the projects.

  Returns one row per calendar day in the period (gap-filled with zeros).
  """
  @spec llm_usage_series(project_ids(), String.t()) :: [
          %{
            date: Date.t(),
            tokens: non_neg_integer(),
            cost_cents: non_neg_integer(),
            generations: non_neg_integer()
          }
        ]
  def llm_usage_series(project_ids, period \\ "30d") do
    days = period_to_days(period)
    start_date = Date.add(Date.utc_today(), -days)
    start_dt = period_start_dt(period)

    rows =
      project_ids
      |> scoped_query(LlmUsage)
      |> where([u], u.inserted_at >= ^start_dt)
      |> group_by([u], fragment("?::date", u.inserted_at))
      |> order_by([u], fragment("?::date", u.inserted_at))
      |> select([u], %{
        date: fragment("?::date", u.inserted_at),
        tokens: sum(u.input_tokens) + sum(u.output_tokens),
        cost_cents: sum(u.cost_cents),
        generations: count(u.id)
      })
      |> Repo.all()

    lookup = Map.new(rows, fn r -> {r.date, r} end)
    today = Date.utc_today()

    Date.range(start_date, today)
    |> Enum.map(fn date ->
      case Map.get(lookup, date) do
        nil ->
          %{date: date, tokens: 0, cost_cents: 0, generations: 0}

        row ->
          %{
            date: date,
            tokens: row.tokens || 0,
            cost_cents: row.cost_cents || 0,
            generations: row.generations || 0
          }
      end
    end)
  end
end
