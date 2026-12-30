defmodule BlackboexWeb.Components.TimeFormat do
  @moduledoc "Times in words, for people."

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

  @doc ~S|How long ago a time was: "5 min ago".|
  @spec since(DateTime.t(), DateTime.t()) :: String.t()
  def since(time, now) do
    minutes = div(DateTime.diff(now, time, :second), 60)

    cond do
      minutes < 1 -> "just now"
      minutes < 60 -> "#{minutes} min ago"
      minutes < 24 * 60 -> "#{div(minutes, 60)} h ago"
      minutes < 48 * 60 -> "1 day ago"
      true -> "#{div(minutes, 24 * 60)} days ago"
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
      -1 -> "Yesterday"
      days when days in -300..300 -> Calendar.strftime(date, "%a, %b %-d")
      _other_year -> Calendar.strftime(date, "%b %-d, %Y")
    end
  end

  @spec clock(NaiveDateTime.t()) :: String.t()
  def clock(local), do: Calendar.strftime(local, "%H:%M")

  @doc ~S|"America/Sao_Paulo" is "Sao Paulo".|
  @spec city(String.t()) :: String.t()
  def city(timezone), do: timezone |> String.split("/") |> List.last() |> String.replace("_", " ")

  defp hours(hours, 0), do: "#{hours} h"
  defp hours(hours, minutes), do: "#{hours} h #{minutes} min"
end
