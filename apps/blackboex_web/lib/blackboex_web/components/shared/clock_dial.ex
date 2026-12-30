defmodule BlackboexWeb.Components.Shared.ClockDial do
  @moduledoc """
  Hours and days at a glance. `<.clock_dial>` is a 24-hour ring, with midnight at the top and some
  hours lit. `<.week_strip>` lights the days of the week. The lit parts use the text color.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Icon

  @week [{1, "M"}, {2, "T"}, {3, "W"}, {4, "T"}, {5, "F"}, {6, "S"}, {0, "S"}]

  attr :hours, :list, required: true, doc: "0 to 23"
  attr :icon, :string, required: true
  attr :class, :any, default: "text-primary"

  @spec clock_dial(map()) :: Phoenix.LiveView.Rendered.t()
  def clock_dial(assigns) do
    ~H"""
    <div class={["relative flex size-11 shrink-0 items-center justify-center", @class]}>
      <svg
        viewBox="0 0 44 44"
        class="absolute inset-0 size-full -rotate-90"
        fill="none"
        stroke-width="4"
        aria-hidden="true"
      >
        <circle
          cx="22"
          cy="22"
          r="19"
          pathLength="24"
          stroke-dasharray="0.7 0.3"
          class="stroke-muted"
        />
        <circle
          :for={hour <- @hours}
          cx="22"
          cy="22"
          r="19"
          pathLength="24"
          stroke="currentColor"
          stroke-dasharray="0.7 23.3"
          stroke-dashoffset={-hour}
        />
      </svg>
      <.icon name={@icon} class="size-4" />
    </div>
    """
  end

  attr :days, :list, required: true, doc: "0 is Sunday"
  attr :class, :any, default: "text-primary"

  @spec week_strip(map()) :: Phoenix.LiveView.Rendered.t()
  def week_strip(assigns) do
    assigns = assign(assigns, :week, @week)

    ~H"""
    <div class={["flex gap-0.5 text-2xs font-semibold", @class]} aria-hidden="true">
      <span
        :for={{day, letter} <- @week}
        class={[
          "flex size-4 items-center justify-center rounded-sm",
          if(day in @days, do: "bg-current/20", else: "text-muted-foreground/40")
        ]}
      >
        {letter}
      </span>
    </div>
    """
  end
end
