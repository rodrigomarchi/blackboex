defmodule BlackboexWeb.Components.Shared.DayCalendar do
  @moduledoc "A calendar of the next weeks with some days lit. Lit days use the text color."
  use BlackboexWeb.Component

  attr :today, Date, required: true
  attr :lit, :any, required: true, doc: "function that says if a date is lit"
  attr :weeks, :integer, default: 5
  attr :class, :any, default: "text-primary"

  @spec day_calendar(map()) :: Phoenix.LiveView.Rendered.t()
  def day_calendar(assigns) do
    monday = Date.beginning_of_week(assigns.today)
    dates = for offset <- 0..(assigns.weeks * 7 - 1), do: Date.add(monday, offset)
    assigns = assign(assigns, :dates, dates)

    ~H"""
    <div class={["grid grid-cols-7 gap-1 text-center text-xs", @class]} data-role="day-calendar">
      <span :for={letter <- ~w(M T W T F S S)} class="pb-1 text-2xs text-muted-foreground">
        {letter}
      </span>
      <span
        :for={date <- @dates}
        title={Calendar.strftime(date, "%A, %B %-d")}
        class={[
          "flex h-7 items-center justify-center rounded-md tabular-nums",
          cond do
            Date.before?(date, @today) -> "text-muted-foreground/30"
            @lit.(date) -> "bg-current/20 font-semibold"
            true -> "text-muted-foreground/70"
          end,
          date == @today && "ring-1 ring-foreground/40"
        ]}
      >
        {if date.day == 1, do: Calendar.strftime(date, "%b"), else: date.day}
      </span>
    </div>
    """
  end
end
