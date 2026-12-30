defmodule BlackboexWeb.Components.Shared.HowTo do
  @moduledoc "One way to use something, with its picture: in a flow, with an agent, in a chat."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Shared.IconBadge

  attr :icon, :string, required: true
  attr :color, :string, required: true, doc: "of `icon_badge`"
  attr :title, :string, required: true
  slot :inner_block, required: true

  @spec how_to(map()) :: Phoenix.LiveView.Rendered.t()
  def how_to(assigns) do
    ~H"""
    <div class="flex gap-3">
      <.icon_badge icon={@icon} color={@color} />
      <div>
        <h3 class="text-sm font-semibold">{@title}</h3>
        <p class="text-muted-caption">{render_slot(@inner_block)}</p>
      </div>
    </div>
    """
  end
end
