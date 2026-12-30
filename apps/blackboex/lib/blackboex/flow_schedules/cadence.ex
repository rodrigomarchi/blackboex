defmodule Blackboex.FlowSchedules.Cadence do
  @moduledoc """
  How often a schedule runs, the way people say it. The screens show and edit a cadence, and the
  database keeps its cron expression. An expression that has no simple form is `:custom`.
  """

  @enforce_keys [:kind]
  defstruct kind: :daily,
            interval: 15,
            minute: 0,
            hours: [9],
            weekdays: [1, 2, 3, 4, 5],
            days: [1],
            cron: ""

  @type kind :: :minutes | :hourly | :daily | :weekly | :monthly | :custom
  @type t :: %__MODULE__{
          kind: kind(),
          interval: pos_integer(),
          minute: 0..59,
          hours: [0..23],
          weekdays: [0..6],
          days: [1..31],
          cron: String.t()
        }

  @intervals [1, 2, 5, 10, 15, 20, 30]
  @weekday_names ~w(Sunday Monday Tuesday Wednesday Thursday Friday Saturday)

  @doc "Every how many minutes a `:minutes` cadence can run. They all divide an hour."
  @spec intervals() :: [pos_integer()]
  def intervals, do: @intervals

  @spec to_cron(t()) :: String.t()
  def to_cron(%{kind: :minutes, interval: 1}), do: "* * * * *"
  def to_cron(%{kind: :minutes, interval: interval}), do: "*/#{interval} * * * *"
  def to_cron(%{kind: :hourly, minute: minute}), do: "#{minute} * * * *"
  def to_cron(%{kind: :daily} = c), do: "#{c.minute} #{list(c.hours)} * * *"

  def to_cron(%{kind: :weekly} = c),
    do: "#{c.minute} #{list(c.hours)} * * #{list(c.weekdays)}"

  def to_cron(%{kind: :monthly} = c), do: "#{c.minute} #{list(c.hours)} #{list(c.days)} * *"
  def to_cron(%{kind: :custom, cron: cron}), do: cron

  @spec from_cron(String.t()) :: t()
  def from_cron(cron) do
    case cadence(String.split(cron)) do
      %__MODULE__{} = cadence -> %{cadence | cron: cron}
      _no_simple_form -> %__MODULE__{kind: :custom, cron: cron}
    end
  end

  @doc "The cadence in words."
  @spec describe(t()) :: String.t()
  def describe(%{kind: :minutes, interval: 1}), do: "Every minute"
  def describe(%{kind: :minutes, interval: interval}), do: "Every #{interval} minutes"
  def describe(%{kind: :hourly, minute: 0}), do: "Every hour, on the hour"
  def describe(%{kind: :hourly, minute: minute}), do: "Every hour at :#{pad(minute)}"
  def describe(%{kind: :daily} = c), do: "Every day #{times(c)}"
  def describe(%{kind: :weekly} = c), do: "#{weekdays(Enum.sort(c.weekdays))} #{times(c)}"

  def describe(%{kind: :monthly, days: [day]} = c),
    do: "Day #{day} of every month #{times(c)}"

  def describe(%{kind: :monthly} = c),
    do: "Days #{sentence(Enum.sort(c.days))} of every month #{times(c)}"

  def describe(%{kind: :custom, cron: cron}), do: "Custom: #{cron}"

  # ── Private ──────────────────────────────────────────────────

  defp cadence(["*", "*", "*", "*", "*"]), do: %__MODULE__{kind: :minutes, interval: 1}

  defp cadence(["*/" <> interval, "*", "*", "*", "*"]) do
    with {interval, ""} when interval in @intervals <- Integer.parse(interval),
         do: %__MODULE__{kind: :minutes, interval: interval}
  end

  defp cadence([minute, "*", "*", "*", "*"]) do
    with [minute] <- numbers(minute), do: %__MODULE__{kind: :hourly, minute: minute}
  end

  defp cadence([minute, hours, days, "*", weekdays]) do
    with [minute] <- numbers(minute),
         [_ | _] = hours <- numbers(hours),
         do: on_days(%__MODULE__{kind: :daily, minute: minute, hours: hours}, days, weekdays)
  end

  defp cadence(_fields), do: nil

  defp on_days(cadence, "*", "*"), do: cadence

  defp on_days(cadence, "*", weekdays) do
    with [_ | _] = weekdays <- numbers(weekdays),
         true <- Enum.max(weekdays) <= 6,
         do: %{cadence | kind: :weekly, weekdays: weekdays}
  end

  defp on_days(cadence, days, "*") do
    with [_ | _] = days <- numbers(days), do: %{cadence | kind: :monthly, days: days}
  end

  defp on_days(_cadence, _days, _weekdays), do: nil

  # "1-3,5" is [1, 2, 3, 5]. Anything else has no simple form
  defp numbers(field) do
    if field =~ ~r/^\d+(-\d+)?(,\d+(-\d+)?)*$/ do
      field |> String.split(",") |> Enum.flat_map(&range/1) |> Enum.uniq() |> Enum.sort()
    end
  end

  defp range(part) do
    case part |> String.split("-") |> Enum.map(&String.to_integer/1) do
      [number] -> [number]
      [first, last] -> Enum.to_list(first..last//1)
    end
  end

  # [1, 2, 3, 5] is "1-3,5"
  defp list(numbers) do
    Enum.map_join(chunks(numbers), ",", fn
      [number] -> "#{number}"
      [first, second] -> "#{first},#{second}"
      numbers -> "#{hd(numbers)}-#{List.last(numbers)}"
    end)
  end

  defp chunks(numbers) do
    numbers
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.chunk_while(
      [],
      fn
        number, [last | _] = chunk when number == last + 1 -> {:cont, [number | chunk]}
        number, [] -> {:cont, [number]}
        number, chunk -> {:cont, Enum.reverse(chunk), [number]}
      end,
      &{:cont, Enum.reverse(&1), []}
    )
  end

  defp times(%{hours: hours, minute: minute}) do
    case chunks(hours) do
      [[first, _, _, _ | _] = chunk] ->
        "every hour from #{time(first, minute)} to #{time(List.last(chunk), minute)}"

      _separate ->
        "at #{hours |> Enum.sort() |> Enum.map(&time(&1, minute)) |> sentence()}"
    end
  end

  defp time(hour, minute), do: "#{pad(hour)}:#{pad(minute)}"
  defp pad(number), do: String.pad_leading("#{number}", 2, "0")

  defp weekdays([1, 2, 3, 4, 5]), do: "Weekdays"
  defp weekdays([0, 6]), do: "Weekends"
  defp weekdays([0, 1, 2, 3, 4, 5, 6]), do: "Every day"
  defp weekdays([day]), do: "Every #{Enum.at(@weekday_names, day)}"

  # A week starts on Monday
  defp weekdays(days) do
    days |> Enum.sort_by(&rem(&1 + 6, 7)) |> Enum.map(&Enum.at(@weekday_names, &1)) |> sentence()
  end

  defp sentence([]), do: "—"
  defp sentence([item]), do: "#{item}"

  defp sentence(items) do
    {last, others} = List.pop_at(items, -1)
    "#{Enum.join(others, ", ")} and #{last}"
  end
end
