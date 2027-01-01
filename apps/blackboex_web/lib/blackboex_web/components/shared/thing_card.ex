defmodule BlackboexWeb.Components.Shared.ThingCard do
  @moduledoc """
  The card of a thing in `<.thing_list>`: a picture of what is inside, its name, what is known
  about it, and a menu with what people can do. The whole card opens the thing.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.DropdownMenu
  import BlackboexWeb.Components.Icon

  alias BlackboexWeb.Things

  # The background of the preview, and the border under the mouse
  @looks %{
    "accent-rose" => {"from-accent-rose/25 to-accent-rose/5", "hover:border-accent-rose"},
    "primary" => {"from-primary/30 to-primary/5", "hover:border-primary"},
    "accent-blue" => {"from-accent-blue/25 to-accent-blue/5", "hover:border-accent-blue"},
    "accent-violet" => {"from-accent-violet/25 to-accent-violet/5", "hover:border-accent-violet"},
    "accent-emerald" =>
      {"from-accent-emerald/25 to-accent-emerald/5", "hover:border-accent-emerald"},
    "accent-sky" => {"from-accent-sky/25 to-accent-sky/5", "hover:border-accent-sky"},
    "accent-teal" => {"from-accent-teal/25 to-accent-teal/5", "hover:border-accent-teal"},
    "accent-amber" => {"from-accent-amber/25 to-accent-amber/5", "hover:border-accent-amber"}
  }

  attr :list, :map, required: true, doc: "`@list` of `BlackboexWeb.Hooks.ThingList`"
  attr :thing, :map, required: true
  attr :allowed, :map, default: nil, doc: "when it is not the same for all: `Things.allowed/2`"
  attr :color, :string, default: nil, doc: "when it is not the one of the area"
  attr :class, :any, default: nil
  slot :preview, required: true, doc: "a picture of what is inside"
  slot :subtitle
  slot :status, doc: "if it works now, next to the name"
  slot :inner_block
  slot :footer
  slot :menu, doc: "more items for the menu: `<.menu_item>`"

  @spec thing_card(map()) :: Phoenix.LiveView.Rendered.t()
  def thing_card(assigns) do
    color = assigns.color || assigns.list.area.color
    {_background, border} = @looks[color]

    assigns =
      assign(assigns,
        name: Things.name(assigns.thing),
        path: Things.path(assigns.list.kind, assigns.list.base, assigns.thing),
        allowed: assigns.allowed || assigns.list.allowed,
        color: color,
        border: border
      )

    ~H"""
    <article
      class={[
        @border,
        "relative flex flex-col rounded-xl border bg-card transition-colors has-[[data-state=open]]:z-20",
        @class
      ]}
      data-role="thing-card"
      data-id={@thing.id}
    >
      <.preview_area color={@color} class="rounded-t-[11px]">{render_slot(@preview)}</.preview_area>
      <div class="flex flex-1 flex-col gap-3 p-4">
        <div class="flex items-start gap-2">
          <div class="min-w-0 flex-1">
            <.link
              navigate={@path}
              class="block truncate text-sm font-semibold after:absolute after:inset-0 focus-visible:outline-none focus-visible:after:rounded-xl focus-visible:after:ring-2 focus-visible:after:ring-ring"
            >
              {@name}
            </.link>
            <div :if={@subtitle != []} class="mt-0.5 line-clamp-2 text-muted-caption">
              {render_slot(@subtitle)}
            </div>
          </div>
          {render_slot(@status)}
          <.thing_menu list={@list} thing={@thing} allowed={@allowed}>
            {render_slot(@menu)}
          </.thing_menu>
        </div>
        {render_slot(@inner_block)}
        <div
          :if={@footer != []}
          class="mt-auto flex items-center gap-3 border-t pt-3 text-xs text-muted-foreground"
        >
          {render_slot(@footer)}
        </div>
      </div>
    </article>
    """
  end

  attr :list, :map, required: true
  attr :thing, :map, required: true
  attr :allowed, :map, default: nil
  slot :inner_block, doc: "more items: `<.menu_item>`"

  @doc "What people can do with a thing, without opening it."
  @spec thing_menu(map()) :: Phoenix.LiveView.Rendered.t()
  def thing_menu(assigns) do
    assigns =
      assign(assigns,
        name: Things.name(assigns.thing),
        path: Things.path(assigns.list.kind, assigns.list.base, assigns.thing),
        allowed: assigns.allowed || assigns.list.allowed
      )

    ~H"""
    <.dropdown_menu class="z-10 -mr-1.5 -mt-1 shrink-0">
      <.dropdown_menu_trigger
        as_tag="button"
        type="button"
        aria-label={"What to do with #{@name}"}
        title="More"
        class="flex size-7 items-center justify-center rounded-md text-muted-foreground hover:bg-accent hover:text-foreground focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring"
      >
        <.icon name="hero-ellipsis-horizontal" class="size-4" />
      </.dropdown_menu_trigger>
      <.dropdown_menu_content align="end" class="w-44 rounded-lg border bg-popover p-1 shadow-lg">
        <.menu_item icon="hero-arrow-right-mini" navigate={@path}>Open</.menu_item>
        {render_slot(@inner_block)}
        <.menu_item
          :if={@allowed.update}
          icon="hero-pencil-mini"
          phx-click="list:ask"
          phx-value-verb="rename"
          phx-value-id={@thing.id}
        >
          Rename
        </.menu_item>
        <.menu_item
          :if={@allowed.update and Things.movable?(@list.kind)}
          icon="hero-folder-arrow-down-mini"
          phx-click="list:ask"
          phx-value-verb="move"
          phx-value-id={@thing.id}
        >
          Move to a project
        </.menu_item>
        <.menu_item
          :if={@allowed.delete}
          icon="hero-trash-mini"
          danger
          phx-click="list:ask"
          phx-value-verb="delete"
          phx-value-id={@thing.id}
        >
          Delete
        </.menu_item>
      </.dropdown_menu_content>
    </.dropdown_menu>
    """
  end

  attr :color, :string, required: true
  attr :class, :any, default: nil
  slot :inner_block, required: true

  @doc "The colored place of a picture."
  @spec preview_area(map()) :: Phoenix.LiveView.Rendered.t()
  def preview_area(assigns) do
    {background, _border} = @looks[assigns.color]
    assigns = assign(assigns, :background, background)

    ~H"""
    <div
      class={[
        @background,
        "flex h-28 items-end justify-center overflow-hidden bg-linear-to-br px-6",
        @class
      ]}
      aria-hidden="true"
    >
      {render_slot(@inner_block)}
    </div>
    """
  end

  attr :class, :any, default: nil
  slot :inner_block, required: true

  @doc "A sheet of paper that comes up from the bottom of the preview."
  @spec preview_sheet(map()) :: Phoenix.LiveView.Rendered.t()
  def preview_sheet(assigns) do
    ~H"""
    <div class={
      classes([
        "w-full max-w-64 translate-y-2 rounded-t-lg border border-b-0 bg-card p-3 shadow-lg",
        @class
      ])
    }>
      {render_slot(@inner_block)}
    </div>
    """
  end
end
