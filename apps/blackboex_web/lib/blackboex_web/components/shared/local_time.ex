defmodule BlackboexWeb.Components.Shared.LocalTime do
  @moduledoc """
  A moment in the time zone of who reads it. The server writes it in UTC, and the browser changes
  the text (`LocalTime` hook). For a time in words, such as "5 min ago", see `TimeFormat`.
  """
  use BlackboexWeb.Component

  attr :id, :string, required: true
  attr :at, :any, required: true, doc: "a `DateTime`, or nil when it did not happen"

  attr :show, :string,
    default: "moment",
    values: ~w(moment day clock),
    doc: "the day and the time, only the day, or the time with seconds"

  attr :class, :any, default: nil

  @spec local_time(map()) :: Phoenix.LiveView.Rendered.t()
  def local_time(%{at: %DateTime{}} = assigns) do
    ~H"""
    <time
      id={@id}
      phx-hook="LocalTime"
      datetime={DateTime.to_iso8601(@at)}
      data-show={@show}
      title={Calendar.strftime(@at, "%Y-%m-%d %H:%M:%S UTC")}
      class={classes(["whitespace-nowrap tabular-nums", @class])}
    >{text(@show, @at)}</time>
    """
  end

  def local_time(assigns), do: ~H|<span class={@class}>—</span>|

  defp text("moment", at), do: Calendar.strftime(at, "%b %-d, %Y, %H:%M UTC")
  defp text("day", at), do: Calendar.strftime(at, "%b %-d, %Y")
  defp text("clock", at), do: Calendar.strftime(at, "%H:%M:%S UTC")
end
