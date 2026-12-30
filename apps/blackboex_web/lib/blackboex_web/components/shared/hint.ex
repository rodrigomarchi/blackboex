defmodule BlackboexWeb.Components.Shared.Hint do
  @moduledoc "A short line of help, warning or error next to what it is about."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Icon

  attr :tone, :string, values: ~w(default warning error), default: "default"
  attr :icon, :string, default: nil
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  @spec hint(map()) :: Phoenix.LiveView.Rendered.t()
  def hint(assigns) do
    # Another name than `:icon`: when only the tone changes, LiveView would keep the old icon
    assigns = assign(assigns, :shown, assigns.icon || icon_name(assigns.tone))

    ~H"""
    <p
      class={classes(["flex items-start gap-1.5 text-xs", tone_class(@tone), @class])}
      role={if @tone == "error", do: "alert"}
      {@rest}
    >
      <.icon :if={@shown} name={@shown} class="mt-px size-3.5 shrink-0" />
      <span>{render_slot(@inner_block)}</span>
    </p>
    """
  end

  defp tone_class("default"), do: "text-muted-foreground"
  defp tone_class("warning"), do: "text-warning-foreground"
  defp tone_class("error"), do: "text-destructive"

  defp icon_name("default"), do: nil
  defp icon_name("warning"), do: "hero-exclamation-triangle-mini"
  defp icon_name("error"), do: "hero-exclamation-circle-mini"
end
