defmodule BlackboexWeb.Components.Shared.Drawer do
  @moduledoc """
  Panel that opens beside the canvas of an editor: a header with an icon, a title and a close
  button, and a body that scrolls.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.Icon

  attr :title, :string, required: true
  attr :icon, :string, default: nil
  attr :icon_class, :any, default: "bg-primary/10 text-primary"
  attr :icon_style, :string, default: nil, doc: "for a color that comes from data"
  attr :on_close, :string, required: true
  attr :on_back, :string, default: nil, doc: "shows a back button in place of the icon"
  attr :on_expand, :string, default: nil, doc: "shows a button that makes the drawer wider"
  attr :expanded, :boolean, default: false
  attr :body_class, :any, default: "p-4 space-y-4"
  attr :rest, :global

  slot :note, doc: "short text after the title"
  slot :inner_block, required: true

  @spec drawer(map()) :: Phoenix.LiveView.Rendered.t()
  def drawer(assigns) do
    ~H"""
    <aside
      class={[
        "flex shrink-0 flex-col border-l bg-card transition-[width] ease-in-out animate-in slide-in-from-right duration-200",
        "max-md:fixed max-md:inset-0 max-md:z-45 max-md:w-full max-md:border-l-0",
        if(@expanded, do: "md:w-[70vw]", else: "md:w-96")
      ]}
      {@rest}
    >
      <div class="flex items-center justify-between border-b px-4 py-3">
        <div class="flex min-w-0 items-center gap-2">
          <.button
            :if={@on_back}
            variant="ghost-muted"
            size="icon-sm"
            phx-click={@on_back}
            title="Back"
          >
            <.icon name="hero-arrow-left" class="size-4" />
          </.button>
          <div
            :if={@icon && !@on_back}
            class={["flex size-7 shrink-0 items-center justify-center rounded-lg", @icon_class]}
            style={@icon_style}
          >
            <.icon name={@icon} class="size-3.5" />
          </div>
          <span class="truncate text-sm font-semibold">{@title}</span>
          {render_slot(@note)}
        </div>
        <div class="flex items-center gap-1">
          <.button
            :if={@on_expand}
            variant="ghost-muted"
            size="icon-sm"
            phx-click={@on_expand}
            title={if @expanded, do: "Collapse", else: "Expand"}
          >
            <.icon
              name={if @expanded, do: "hero-arrows-pointing-in", else: "hero-arrows-pointing-out"}
              class="size-4"
            />
          </.button>
          <.button variant="ghost-muted" size="icon-sm" phx-click={@on_close} title="Close">
            <.icon name="hero-x-mark" class="size-4" />
          </.button>
        </div>
      </div>
      <div class={["flex-1 overflow-y-auto", @body_class]}>{render_slot(@inner_block)}</div>
    </aside>
    """
  end
end
