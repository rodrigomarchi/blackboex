defmodule BlackboexWeb.Components.Shared.ToggleGrid do
  @moduledoc """
  A grid of small values that turn on and off, such as hours or days. Sends `event` with `field`
  and `value`, and the LiveView decides if one or many can be on.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Icon

  attr :options, :list, required: true, doc: "`{value, label}` tuples"
  attr :selected, :list, required: true
  attr :event, :string, required: true
  attr :field, :string, required: true
  attr :cols, :string, values: ~w(7 12 auto), default: "auto"
  attr :icon, :string, default: nil, doc: "says what the row is"
  attr :icon_class, :string, default: "text-muted-foreground"

  @spec toggle_grid(map()) :: Phoenix.LiveView.Rendered.t()
  def toggle_grid(assigns) do
    ~H"""
    <div class="flex items-center gap-2">
      <.icon :if={@icon} name={@icon} class={["size-4 shrink-0", @icon_class]} />
      <div class={["flex-1", cols_class(@cols)]}>
        <button
          :for={{value, label} <- @options}
          type="button"
          aria-pressed={to_string(value in @selected)}
          phx-click={@event}
          phx-value-field={@field}
          value={value}
          class={[
            "h-9 rounded-md text-xs font-medium tabular-nums transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring",
            @cols == "auto" && "px-3.5",
            if(value in @selected,
              do: "bg-primary text-primary-foreground",
              else: "bg-muted/50 text-muted-foreground hover:bg-muted hover:text-foreground"
            )
          ]}
        >
          {label}
        </button>
      </div>
    </div>
    """
  end

  defp cols_class("7"), do: "grid grid-cols-7 gap-1"
  defp cols_class("12"), do: "grid grid-cols-6 gap-1 sm:grid-cols-12"
  defp cols_class("auto"), do: "flex flex-wrap gap-1"
end
