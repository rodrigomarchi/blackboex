defmodule BlackboexWeb.Components.Schedules.ScheduleFormat do
  @moduledoc "Icons, hours and days of a schedule, for the generic components."

  alias Blackboex.FlowSchedules
  alias Blackboex.FlowSchedules.Cadence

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
end
