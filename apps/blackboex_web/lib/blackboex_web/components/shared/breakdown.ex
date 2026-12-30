defmodule BlackboexWeb.Components.Shared.Breakdown do
  @moduledoc """
  Where a total comes from: one row for each part, with its icon, its value and a bar with its share
  of the largest one. The rows come in order, the largest first.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.Shared.Panel

  # The rest is in the last row, so the page never has a list without end
  @most_rows 12

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :icon, :string, required: true
  attr :icon_class, :string, default: "text-muted-foreground"
  attr :empty, :string, required: true, doc: "what to say when there is nothing"

  attr :rows, :list,
    required: true,
    doc:
      "maps with `:key`, `:name`, `:icon`, `:color` (of `icon_badge`), `:amount` (a number, for " <>
        "the bar), `:value` (its text), `:detail` and, if it has one, `:path`"

  slot :row_end, doc: "something at the end of each row, such as a button. Gets the row"

  @spec breakdown(map()) :: Phoenix.LiveView.Rendered.t()
  def breakdown(assigns) do
    {rows, others} = Enum.split(assigns.rows, @most_rows)
    top = rows |> Enum.map(& &1.amount) |> Enum.max(fn -> 0 end)
    assigns = assign(assigns, rows: rows, others: length(others), top: max(top, 1))

    ~H"""
    <.panel id={@id} padding="none" class="flex flex-col">
      <h3 class="flex items-center gap-2 border-b px-4 py-3 text-sm font-semibold">
        <.icon name={@icon} class={"size-4 #{@icon_class}"} />
        {@title}
      </h3>
      <p :if={@rows == []} class="px-4 py-8 text-center text-muted-caption">{@empty}</p>
      <ul :if={@rows != []} class="divide-y">
        <li :for={row <- @rows} class="flex items-center gap-3 px-4 py-3" data-role="breakdown-row">
          <.icon_badge icon={row.icon} color={row.color} />
          <div class="min-w-0 flex-1">
            <div class="flex items-baseline justify-between gap-3">
              <.link
                :if={row[:path]}
                navigate={row.path}
                class="truncate text-sm font-medium hover:underline"
              >
                {row.name}
              </.link>
              <span :if={!row[:path]} class="truncate text-sm font-medium">{row.name}</span>
              <span class="shrink-0 text-sm font-semibold tabular-nums">{row.value}</span>
            </div>
            <div class="mt-1.5 h-1.5 rounded-full bg-chart-1/15">
              <div
                :if={row.amount > 0}
                class="h-full min-w-1 rounded-full bg-chart-1"
                style={"width: #{Float.round(row.amount / @top * 100, 1)}%"}
              />
            </div>
            <p class="mt-1 truncate text-muted-caption">{row.detail}</p>
          </div>
          {render_slot(@row_end, row)}
        </li>
      </ul>
      <p :if={@others > 0} class="border-t px-4 py-2 text-muted-caption">
        And {@others} more that spent less.
      </p>
    </.panel>
    """
  end
end
