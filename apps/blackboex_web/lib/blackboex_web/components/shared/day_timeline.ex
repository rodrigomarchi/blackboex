defmodule BlackboexWeb.Components.Shared.DayTimeline do
  @moduledoc """
  The next 24 hours, with a lane for each thing and a mark for each time something happens. The
  left edge is now. Nights are darker, so a time is easy to place. Marks use the text color.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Icon

  @day 24 * 60 * 60

  attr :lanes, :list,
    required: true,
    doc: "maps with `:name`, `:marks` (`{time, title}`) and `:full`, for one that never stops"

  attr :now, DateTime, required: true
  attr :local_now, NaiveDateTime, required: true, doc: "now, for who looks at the page"
  attr :icon, :string, required: true
  attr :icon_class, :string, default: "text-muted-foreground"
  attr :class, :any, default: "text-primary"

  @spec day_timeline(map()) :: Phoenix.LiveView.Rendered.t()
  def day_timeline(assigns) do
    assigns = assign(assigns, :hours, hours(assigns.local_now))

    ~H"""
    <div
      class={["grid grid-cols-[8rem_1fr] sm:grid-cols-[13rem_1fr]", @class]}
      data-role="day-timeline"
    >
      <div />
      <div class="relative h-7 text-2xs">
        <span class="absolute left-0 font-semibold">Now</span>
        <span
          :for={hour <- @hours}
          :if={hour.label}
          class={[
            "absolute -translate-x-1/2 tabular-nums",
            if(hour.midnight, do: "font-semibold text-foreground", else: "text-muted-foreground"),
            !hour.on_phone && "hidden sm:block"
          ]}
          style={"left: #{hour.left}%"}
        >
          {hour.label}
        </span>
      </div>

      <%= for lane <- @lanes do %>
        <div class="flex h-9 items-center gap-2 border-t pr-4">
          <.icon name={@icon} class={["size-3 shrink-0", @icon_class]} />
          <span class="truncate text-xs text-foreground">{lane.name}</span>
        </div>
        <div class="relative h-9 overflow-hidden border-t shadow-[inset_1px_0_0_currentColor]">
          <span
            :for={hour <- @hours}
            class={["absolute inset-y-0 border-l border-border/40", hour.night && "bg-black/15"]}
            style={"left: #{hour.left}%; width: #{100 / 24}%"}
          />
          <span :if={lane.full} class="timeline-band absolute inset-x-0 top-3 h-3" />
          <span
            :for={{time, title} <- lane.marks}
            :if={!lane.full}
            title={title}
            data-role="timeline-mark"
            class="absolute top-2 h-5 w-1 rounded-full bg-current"
            style={"left: #{percent(DateTime.diff(time, @now))}%"}
          />
        </div>
      <% end %>
    </div>
    """
  end

  defp hours(local_now) do
    start = %{NaiveDateTime.truncate(local_now, :second) | minute: 0, second: 0}

    for offset <- 0..24 do
      time = NaiveDateTime.add(start, offset, :hour)
      left = percent(NaiveDateTime.diff(time, local_now))

      %{
        left: left,
        night: time.hour < 6 or time.hour >= 22,
        midnight: time.hour == 0,
        label: label(time, left),
        on_phone: rem(time.hour, 6) == 0 and left > 18
      }
    end
  end

  # The edges have no room for a label
  defp label(_time, left) when left < 5 or left > 97, do: nil
  defp label(%{hour: 0} = time, _left), do: Calendar.strftime(time, "%a %-d")

  defp label(%{hour: hour} = time, _left) when rem(hour, 3) == 0,
    do: Calendar.strftime(time, "%H:%M")

  defp label(_time, _left), do: nil

  defp percent(seconds), do: Float.round(seconds * 100 / @day, 3)
end
