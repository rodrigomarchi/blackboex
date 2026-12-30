defmodule BlackboexWeb.Components.Shared.MonthNav do
  @moduledoc "Goes from one month to another. Each one is a link with `?month=2026-12`."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.Icon

  attr :month, Date, required: true, doc: "any day of the month"
  attr :path, :string, required: true

  @spec month_nav(map()) :: Phoenix.LiveView.Rendered.t()
  def month_nav(assigns) do
    first = Date.beginning_of_month(assigns.month)
    this_month = Date.beginning_of_month(Date.utc_today())

    assigns =
      assign(assigns,
        first: first,
        previous: Date.shift(first, month: -1),
        next: Date.shift(first, month: 1),
        last?: Date.compare(first, this_month) != :lt
      )

    ~H"""
    <nav class="flex items-center gap-1" aria-label="Month">
      <.button
        variant="outline"
        size="icon-sm"
        patch={"#{@path}?month=#{month_param(@previous)}"}
        aria-label="Previous month"
      >
        <.icon name="hero-chevron-left-mini" class="size-4" />
      </.button>
      <span class="min-w-36 text-center text-sm font-semibold" data-role="month">
        {Calendar.strftime(@first, "%B %Y")}
      </span>
      <.button
        :if={!@last?}
        variant="outline"
        size="icon-sm"
        patch={"#{@path}?month=#{month_param(@next)}"}
        aria-label="Next month"
      >
        <.icon name="hero-chevron-right-mini" class="size-4" />
      </.button>
    </nav>
    """
  end

  @doc "The month of the address. Anything that is not a month, or did not come yet, is this one."
  @spec read_month(term()) :: Date.t()
  def read_month(param) do
    this_month = Date.beginning_of_month(Date.utc_today())

    with true <- is_binary(param),
         {:ok, month} <- Date.from_iso8601(param <> "-01"),
         true <- month.year >= 2000 and Date.compare(month, this_month) != :gt do
      month
    else
      _no_month -> this_month
    end
  end

  defp month_param(date), do: Calendar.strftime(date, "%Y-%m")
end
