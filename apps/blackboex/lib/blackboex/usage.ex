defmodule Blackboex.Usage do
  @moduledoc """
  How much the flows and the APIs of some projects work: how many times, how many failed, how long
  it took and when. What AI costs is in `Blackboex.LLM.spending_report/2`.
  """

  alias Blackboex.Apis.Api
  alias Blackboex.Repo
  alias Blackboex.Usage.UsageQueries

  @type period :: :day | :week | :month
  @type moment :: %{at: DateTime.t(), total: non_neg_integer(), failed: non_neg_integer()}
  @type part :: %{
          id: Ecto.UUID.t(),
          project_id: Ecto.UUID.t(),
          name: String.t(),
          slug: String.t(),
          total: non_neg_integer(),
          failed: non_neg_integer(),
          average_ms: float() | nil
        }
  @type report :: %{
          total: non_neg_integer(),
          failed: non_neg_integer(),
          waited: non_neg_integer(),
          average_ms: float() | nil,
          slow_ms: float() | nil,
          moments: [moment()],
          top: [part()]
        }
  @type api_use :: %{
          days: [non_neg_integer()],
          total: non_neg_integer(),
          errors: non_neg_integer(),
          latency: float() | nil
        }

  @hours 24
  @days %{week: 7, month: 30}

  @doc "The runs of the flows in the last 24 hours, 7 days or 30 days, without the tests."
  @spec flows([Ecto.UUID.t()], period()) :: report()
  def flows(project_ids, period), do: report(&UsageQueries.flow_runs(project_ids, &1), period)

  @doc "The calls of the APIs in the last 24 hours, 7 days or 30 days."
  @spec apis([Ecto.UUID.t()], period()) :: report()
  def apis(project_ids, period), do: report(&UsageQueries.api_calls(project_ids, &1), period)

  @doc "The calls of each API in the last days: how many in each day, the errors and the latency."
  @spec of_apis([Api.t()], pos_integer()) :: %{Ecto.UUID.t() => api_use()}
  def of_apis(apis, days) do
    ids = Enum.map(apis, & &1.id)
    [first | _] = all = days(days)
    by_api = first |> UsageQueries.daily_calls(ids) |> Repo.all() |> Enum.group_by(& &1.id)
    Map.new(ids, &{&1, api_use(by_api[&1] || [], all)})
  end

  # Each report is the same three questions about other rows
  defp report(source, period) do
    {unit, times} = times(period)
    work = source.(hd(times))
    found = work |> UsageQueries.by_time(unit) |> Repo.all() |> Map.new(&{key(&1.at), &1})

    work
    |> UsageQueries.totals()
    |> Repo.one()
    |> Map.merge(%{
      moments: Enum.map(times, &moment(&1, found[key(&1)])),
      top: work |> UsageQueries.top() |> Repo.all()
    })
  end

  defp moment(at, nil), do: %{at: at, total: 0, failed: 0}
  defp moment(at, row), do: %{at: at, total: row.total, failed: row.failed}

  # The database gives a time without a zone
  defp key(at), do: Calendar.strftime(at, "%Y-%m-%d %H")

  defp times(:day) do
    now = DateTime.utc_now(:second)
    hour = %{now | minute: 0, second: 0}
    {:hour, for(ago <- (@hours - 1)..0//-1, do: DateTime.add(hour, -ago, :hour))}
  end

  defp times(period), do: {:day, days(@days[period])}

  defp days(count) do
    today = DateTime.new!(Date.utc_today(), ~T[00:00:00])
    for ago <- (count - 1)..0//-1, do: DateTime.add(today, -ago, :day)
  end

  defp api_use(rows, days) do
    calls = Map.new(rows, &{&1.day, &1.calls})
    total = Enum.sum_by(rows, & &1.calls)

    %{
      days: Enum.map(days, &Map.get(calls, DateTime.to_date(&1), 0)),
      total: total,
      errors: Enum.sum_by(rows, & &1.errors),
      latency: if(total > 0, do: Enum.sum_by(rows, & &1.ms) / total)
    }
  end
end
