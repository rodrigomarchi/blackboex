defmodule Blackboex.FlowSchedules.Cron do
  @moduledoc """
  Cron expressions: checks them and finds their runs in the local time of a time zone.
  PostgreSQL knows the time zones, so the app does not need a database of its own.
  """

  import Ecto.Query, only: [from: 2]

  alias Blackboex.Repo
  alias Oban.Cron.Expression

  @regions "^(UTC|(Africa|America|Asia|Atlantic|Australia|Europe|Indian|Pacific)/.*)$"

  @doc "Checks an expression. A date that never comes, such as February 31, is an error."
  @spec parse(String.t()) :: {:ok, Expression.t()} | {:error, String.t()}
  def parse(cron) do
    case Expression.parse(cron) do
      {:ok, %{reboot?: true}} -> {:error, "is not a time"}
      {:ok, expression} -> {:ok, expression}
      {:error, _exception} -> {:error, "is not a cron expression, or that day never comes"}
    end
  end

  @doc """
  The runs after `from`, in UTC: at most `:limit`, and none after `:until`. A time that does not
  exist when the clocks change runs an hour later.
  """
  @spec runs(Expression.t(), String.t(), DateTime.t(), limit: pos_integer(), until: DateTime.t()) ::
          [DateTime.t()]
  def runs(expression, timezone, from, opts) do
    [start] = to_local([from], timezone)
    until = opts[:until]

    start
    |> DateTime.from_naive!("Etc/UTC")
    |> Stream.iterate(&Expression.next_at(expression, &1))
    |> Stream.drop(1)
    |> Stream.take_while(&(until == nil or DateTime.diff(&1, until, :day) < 2))
    |> Enum.take(Keyword.fetch!(opts, :limit))
    |> Enum.map(&DateTime.to_naive/1)
    |> to_utc(timezone)
    |> Enum.filter(&(until == nil or DateTime.compare(&1, until) != :gt))
  end

  @doc "Whether the expression runs on a day."
  @spec on?(Expression.t(), Date.t()) :: boolean()
  def on?(expression, date) do
    date.month in expression.months and date.day in expression.days and
      rem(Date.day_of_week(date), 7) in expression.weekdays
  end

  @spec to_local([DateTime.t()], String.t()) :: [NaiveDateTime.t()]
  def to_local(times, timezone) do
    %{rows: rows} =
      Repo.query!(
        "SELECT t AT TIME ZONE $2 FROM unnest($1::timestamptz[]) WITH ORDINALITY AS u(t, n) ORDER BY n",
        [times, timezone]
      )

    List.flatten(rows)
  end

  @doc "Names of the time zones."
  @spec timezones() :: [String.t()]
  def timezones do
    Repo.all(
      from z in "pg_timezone_names",
        where: fragment("? ~ ?", z.name, ^@regions),
        order_by: [desc: z.name == "UTC", asc: z.name],
        select: z.name
    )
  end

  @spec timezone?(String.t()) :: boolean()
  def timezone?(name),
    do: Repo.exists?(from z in "pg_timezone_names", where: z.name == ^name, select: 1)

  # ── Private ──────────────────────────────────────────────────

  defp to_utc(times, timezone) do
    %{rows: rows} =
      Repo.query!(
        "SELECT t AT TIME ZONE $2 FROM unnest($1::timestamp[]) WITH ORDINALITY AS u(t, n) ORDER BY n",
        [times, timezone]
      )

    List.flatten(rows)
  end
end
