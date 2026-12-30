defmodule BlackboexWeb.Components.Schedules.ScheduleFormat do
  @moduledoc "Words, icons, hours and days of a schedule, for the generic components."

  alias Blackboex.FlowSchedules
  alias Blackboex.FlowSchedules.Cadence

  @doc ~S|How long until a time: "in 2 h 14 min".|
  @spec until(DateTime.t(), DateTime.t()) :: String.t()
  def until(time, now) do
    minutes = div(DateTime.diff(time, now, :second) + 59, 60)

    cond do
      minutes < 1 -> "now"
      minutes < 60 -> "in #{minutes} min"
      minutes < 24 * 60 -> "in #{hours(div(minutes, 60), rem(minutes, 60))}"
      minutes < 48 * 60 -> "in 1 day"
      true -> "in #{div(minutes, 24 * 60)} days"
    end
  end

  @doc ~S|A local time, close to today: "Tomorrow, 09:00".|
  @spec moment(NaiveDateTime.t(), Date.t()) :: String.t()
  def moment(local, today), do: "#{day(NaiveDateTime.to_date(local), today)}, #{clock(local)}"

  @spec day(Date.t(), Date.t()) :: String.t()
  def day(date, today) do
    case Date.diff(date, today) do
      0 -> "Today"
      1 -> "Tomorrow"
      days when days in 2..300 -> Calendar.strftime(date, "%a, %b %-d")
      _other_year -> Calendar.strftime(date, "%b %-d, %Y")
    end
  end

  @spec clock(NaiveDateTime.t()) :: String.t()
  def clock(local), do: Calendar.strftime(local, "%H:%M")

  @doc ~S|"America/Sao_Paulo" is "Sao Paulo".|
  @spec city(String.t()) :: String.t()
  def city(timezone), do: timezone |> String.split("/") |> List.last() |> String.replace("_", " ")

  @spec cadence_icon(Cadence.kind()) :: String.t()
  def cadence_icon(:minutes), do: "hero-arrow-path"
  def cadence_icon(:hourly), do: "hero-clock"
  def cadence_icon(:daily), do: "hero-sun"
  def cadence_icon(:weekly), do: "hero-calendar"
  def cadence_icon(:monthly), do: "hero-calendar-days"
  def cadence_icon(:custom), do: "hero-command-line"

  @doc "The hours of the day when it runs."
  @spec cadence_hours(Cadence.t()) :: [0..23]
  def cadence_hours(cadence), do: field(cadence, :hours)

  @doc "The days of the week when it runs. A month has none."
  @spec cadence_weekdays(Cadence.t()) :: [0..6]
  def cadence_weekdays(%{kind: :monthly}), do: []
  def cadence_weekdays(cadence), do: field(cadence, :weekdays)

  @doc "Says if it runs on a date."
  @spec runs_on(Cadence.t()) :: (Date.t() -> boolean())
  def runs_on(cadence) do
    case expression(cadence) do
      {:ok, expression} -> &FlowSchedules.on?(expression, &1)
      _invalid -> fn _date -> false end
    end
  end

  defp field(cadence, field) do
    case expression(cadence) do
      {:ok, expression} -> expression |> Map.fetch!(field) |> Enum.to_list()
      _invalid -> []
    end
  end

  defp expression(cadence), do: cadence |> Cadence.to_cron() |> FlowSchedules.parse_cron()

  defp hours(hours, 0), do: "#{hours} h"
  defp hours(hours, minutes), do: "#{hours} h #{minutes} min"
end
