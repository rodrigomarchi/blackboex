defmodule BlackboexWeb.Components.Shared.TitledPanel do
  @moduledoc "A panel with an icon and a title at the top, for one subject of a page. Its content goes to the edges."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Shared.Panel

  attr :title, :string, required: true
  attr :icon, :string, required: true
  attr :icon_class, :string, default: "text-muted-foreground"
  attr :count, :integer, default: nil, doc: "how many there are, next to the title"
  attr :path, :string, default: nil, doc: "the page that has all of it"
  attr :path_label, :string, default: "See all"
  attr :rest, :global
  slot :inner_block, required: true

  @spec titled_panel(map()) :: Phoenix.LiveView.Rendered.t()
  def titled_panel(assigns) do
    ~H"""
    <.panel padding="none" class="flex flex-col" {@rest}>
      <div class="flex items-center gap-2 border-b px-4 py-3">
        <.icon name={@icon} class={["size-4 shrink-0", @icon_class]} />
        <h3 class="text-sm font-semibold">{@title}</h3>
        <span :if={@count} class="text-sm tabular-nums text-muted-foreground">{@count}</span>
        <.link
          :if={@path}
          navigate={@path}
          class="ml-auto inline-flex items-center gap-1 text-xs text-muted-foreground hover:text-foreground"
        >
          {@path_label} <.icon name="hero-arrow-right-mini" class="size-3.5" />
        </.link>
      </div>
      {render_slot(@inner_block)}
    </.panel>
    """
  end
end
