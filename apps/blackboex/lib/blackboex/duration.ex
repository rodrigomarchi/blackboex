defmodule Blackboex.Duration do
  @moduledoc "A time in milliseconds as a person says it."

  @units [{3_600_000, "hour"}, {60_000, "minute"}, {1_000, "second"}]

  @doc """
  The time in its largest exact unit: `"5 seconds"`, `"1 minute"`, `"90 seconds"`.
  """
  @spec words(non_neg_integer()) :: String.t()
  def words(ms) do
    case Enum.find(@units, fn {size, _name} -> ms >= size and rem(ms, size) == 0 end) do
      {^ms, name} -> "1 #{name}"
      {size, name} -> "#{div(ms, size)} #{name}s"
      nil -> "#{ms}ms"
    end
  end
end
