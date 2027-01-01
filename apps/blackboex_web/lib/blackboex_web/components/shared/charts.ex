defmodule BlackboexWeb.Components.Shared.Charts do
  @moduledoc """
  A chart of bars for one series, such as a number for each day. It is plain HTML, without
  JavaScript. For a small one without axes use `mini_bars`.
  """

  use BlackboexWeb.Component

  # No more labels than this fit below the bars
  @most_labels 8

  attr :data, :list, required: true, doc: "maps with `:label` and `:value`"
  attr :title, :string, default: "", doc: "what the numbers are"
  attr :color, :string, default: "var(--color-chart-1)"
  attr :format, :any, default: nil, doc: "a function that writes a value, for amounts and times"
  attr :class, :any, default: "h-48", doc: "the height of the bars"
  attr :rest, :global

  @spec bar_chart(map()) :: Phoenix.LiveView.Rendered.t()
  def bar_chart(assigns) do
    values = Enum.map(assigns.data, & &1.value)
    # There is no half of a run
    smallest = if Enum.all?(values, &is_integer/1), do: 1, else: 0
    ticks = values |> Enum.max(fn -> 0 end) |> ticks(smallest)
    top = List.last(ticks)

    assigns =
      assign(assigns,
        ticks: ticks,
        top: if(top > 0, do: top, else: 1),
        write: assigns.format || (&to_string/1),
        every: max(ceil(length(assigns.data) / @most_labels), 1)
      )

    ~H"""
    <figure class="w-full" {@rest}>
      <figcaption :if={@title != ""} class="mb-3 text-sm font-medium text-muted-foreground">
        {@title}
      </figcaption>
      <div class={classes(["relative ml-14 mt-2", @class])}>
        <div
          :for={tick <- @ticks}
          class="absolute inset-x-0 border-t border-border/60"
          style={"bottom: #{share(tick, @top)}%"}
        >
          <span class="absolute right-full -translate-y-1/2 pr-2 text-2xs tabular-nums text-muted-foreground">
            {@write.(tick)}
          </span>
        </div>
        <div class="absolute inset-0 flex items-end gap-0.5">
          <div
            :for={point <- @data}
            class="group relative flex h-full min-w-0 flex-1 items-end justify-center rounded-sm hover:bg-muted/40"
            data-role="bar"
          >
            <div
              :if={point.value > 0}
              class="w-full max-w-6 rounded-t transition-[filter] group-hover:brightness-125"
              style={"height: max(#{share(point.value, @top)}%, 2px); background: #{@color}"}
            />
            <div class="pointer-events-none absolute bottom-full z-10 mb-1 whitespace-nowrap rounded-md border bg-popover px-2 py-1 text-xs opacity-0 shadow-md transition-opacity group-hover:opacity-100">
              <span class="font-semibold text-foreground">{@write.(point.value)}</span>
              <span class="ml-1 text-muted-foreground">{point.label}</span>
            </div>
          </div>
        </div>
      </div>
      <div class="ml-14 mt-1.5 flex gap-0.5 text-2xs text-muted-foreground" aria-hidden="true">
        <div
          :for={{point, index} <- Enum.with_index(@data)}
          class="flex min-w-0 flex-1 justify-center"
        >
          <span :if={rem(index, @every) == 0} class="whitespace-nowrap">{point.label}</span>
        </div>
      </div>
    </figure>
    """
  end

  # Clean numbers from zero to the first one that no bar passes
  defp ticks(highest, _smallest) when highest <= 0, do: [0]

  defp ticks(highest, smallest) do
    step = max(step(highest / 3), smallest)
    Enum.map(0..ceil(highest / step), &whole(&1 * step))
  end

  defp step(rough) do
    power = :math.pow(10, floor(:math.log10(rough)))
    power * Enum.find([1, 2, 2.5, 5, 10], &(rough <= &1 * power))
  end

  defp whole(value), do: if(value == trunc(value), do: trunc(value), else: Float.round(value, 4))

  defp share(value, top), do: Float.round(value / top * 100, 2)
end
