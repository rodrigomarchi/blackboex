defmodule BlackboexWeb.Components.Shared.MiniBars do
  @moduledoc "A small chart for a card: one bar for each day, without axes. The color is the text color."
  use BlackboexWeb.Component

  attr :values, :list, required: true, doc: "numbers, oldest first"
  attr :label, :string, required: true, doc: "what they are, for the hover and screen readers"
  attr :bar, :string, default: "w-1.5", doc: "the width of each bar"
  attr :class, :any, default: nil

  @spec mini_bars(map()) :: Phoenix.LiveView.Rendered.t()
  def mini_bars(assigns) do
    assigns = assign(assigns, :max, Enum.max([1 | assigns.values]))

    ~H"""
    <div
      class={classes(["flex h-8 items-end gap-0.5", @class])}
      role="img"
      aria-label={@label}
      title={@label}
    >
      <span
        :for={value <- @values}
        class={[@bar, "rounded-sm bg-current", value == 0 && "opacity-20"]}
        style={"height: #{max(round(value / @max * 100), 8)}%"}
      />
    </div>
    """
  end
end
