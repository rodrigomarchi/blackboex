defmodule BlackboexWeb.Components.Shared.ChoiceTiles do
  @moduledoc """
  Tiles with an icon, to choose one of a few options that deserve a picture. For two or three
  parts of the same list use `pill_link`. Sends `event` with `field` and `value`.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Icon

  attr :options, :list, required: true, doc: "`{value, label, icon}` tuples"
  attr :selected, :any, required: true
  attr :event, :string, required: true
  attr :field, :string, required: true
  attr :label, :string, required: true, doc: "read by screen readers"
  attr :disabled, :list, default: [], doc: "values that cannot be chosen now. Say why in a hint"
  attr :cols, :string, values: ~w(2 3 4 5 6), default: "6"

  @spec choice_tiles(map()) :: Phoenix.LiveView.Rendered.t()
  def choice_tiles(assigns) do
    ~H"""
    <div class={["grid gap-2", cols_class(@cols)]} role="radiogroup" aria-label={@label}>
      <button
        :for={{value, label, icon} <- @options}
        type="button"
        role="radio"
        aria-checked={to_string(value == @selected)}
        phx-click={@event}
        phx-value-field={@field}
        value={value}
        disabled={value in @disabled}
        class={[
          "flex flex-col items-center gap-1.5 rounded-lg border px-2 py-3 text-xs font-medium transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring disabled:pointer-events-none disabled:opacity-50",
          if(value == @selected,
            do: "border-primary bg-primary/10 text-foreground",
            else: "text-muted-foreground hover:border-muted-foreground/50 hover:text-foreground"
          )
        ]}
      >
        <.icon name={icon} class="size-5" /> {label}
      </button>
    </div>
    """
  end

  defp cols_class("2"), do: "grid-cols-2"
  defp cols_class("3"), do: "grid-cols-3"
  defp cols_class("4"), do: "grid-cols-2 sm:grid-cols-4"
  defp cols_class("5"), do: "grid-cols-3 sm:grid-cols-5"
  defp cols_class("6"), do: "grid-cols-3 sm:grid-cols-6"
end
