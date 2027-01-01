defmodule BlackboexWeb.Components.Pages.PageTree do
  @moduledoc """
  The pages of a project, one inside the other. Each one shows how it looks from far, its first
  words and when it changed. The hook `TreeDnD` sends `move_node`, and the menu sends `step`.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.DropdownMenu, only: [menu_item: 1]
  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Shared.Pictures
  import BlackboexWeb.Components.Shared.ThingCard, only: [thing_menu: 1]
  import BlackboexWeb.Components.TimeFormat

  alias Blackboex.Pages
  alias BlackboexWeb.Things

  attr :list, :map, required: true, doc: "`@list` of `BlackboexWeb.Hooks.ThingList`"
  attr :tree, :list, required: true, doc: "of `Pages.tree/1`"
  attr :closed, :any, required: true, doc: "the ids of the pages that hide the ones inside"
  attr :now, :any, required: true

  @spec page_tree(map()) :: Phoenix.LiveView.Rendered.t()
  def page_tree(assigns) do
    ~H"""
    <div
      id="page-tree"
      phx-hook={@list.allowed.update && "TreeDnD"}
      data-tree-handle="[data-tree-grip]"
      class="rounded-xl border bg-card p-2"
    >
      <.branch list={@list} nodes={@tree} parent_id="" depth={1} closed={@closed} now={@now} />
    </div>
    """
  end

  attr :list, :map, required: true
  attr :nodes, :list, required: true
  attr :parent_id, :string, required: true, doc: "empty at the top"
  attr :depth, :integer, required: true
  attr :closed, :any, required: true
  attr :now, :any, required: true

  defp branch(assigns) do
    ~H"""
    <ul
      data-tree-list
      data-parent-type="page"
      data-parent-id={@parent_id}
      class={["min-h-1", @depth > 1 && "ml-6 pl-2 sm:ml-9", @depth > 1 && @nodes != [] && "border-l"]}
    >
      <li
        :for={%{page: page, children: inside} <- @nodes}
        id={"page-#{page.id}"}
        data-tree-item
        data-node-id={page.id}
        data-node-type="page"
        data-role="page-row"
      >
        <.row list={@list} page={page} now={@now}>
          <:before>
            <span
              :if={@list.allowed.update}
              data-tree-grip
              title="Drag to move"
              class="relative z-10 flex h-8 w-4 shrink-0 cursor-grab items-center justify-center text-muted-foreground/40 hover:text-foreground"
            >
              <.icon name="hero-ellipsis-vertical-mini" class="size-4" />
            </span>
            <button
              :if={inside != []}
              type="button"
              phx-click="toggle"
              phx-value-id={page.id}
              aria-expanded={to_string(page.id not in @closed)}
              aria-label={"Pages inside #{page.title}"}
              class="relative z-10 flex size-6 shrink-0 items-center justify-center rounded-md text-muted-foreground hover:bg-accent hover:text-foreground"
            >
              <.icon
                name="hero-chevron-right-mini"
                class={"size-4 transition-transform #{if page.id not in @closed, do: "rotate-90"}"}
              />
            </button>
            <span :if={inside == []} class="w-6 shrink-0" />
          </:before>
          <:menu>
            <.menu_item
              :if={@list.allowed.create and @depth < Pages.max_depth()}
              icon="hero-document-plus-mini"
              navigate={"#{@list.base}/new?parent=#{page.id}"}
            >
              New page inside
            </.menu_item>
            <.menu_item
              :for={{by, icon, label} <- steps(@list)}
              icon={icon}
              phx-click="step"
              phx-value-id={page.id}
              phx-value-by={by}
            >
              {label}
            </.menu_item>
          </:menu>
        </.row>
        <.branch
          :if={page.id not in @closed}
          list={@list}
          nodes={inside}
          parent_id={page.id}
          depth={@depth + 1}
          closed={@closed}
          now={@now}
        />
      </li>
    </ul>
    """
  end

  defp steps(%{allowed: %{update: true}}),
    do: [{"up", "hero-arrow-up-mini", "Move up"}, {"down", "hero-arrow-down-mini", "Move down"}]

  defp steps(_list), do: []

  attr :list, :map, required: true

  @doc "The pages that a search found, each one with where it is."
  @spec found_pages(map()) :: Phoenix.LiveView.Rendered.t()
  def found_pages(assigns) do
    ~H"""
    <ul class="rounded-xl border bg-card p-2">
      <li :for={page <- @list.things} data-role="page-row">
        <.row list={@list} page={page} now={@list.details.now} where={where(@list, page)} />
      </li>
    </ul>
    """
  end

  defp where(list, page) do
    case list.details.by_id[page.parent_id] do
      nil -> nil
      parent -> Enum.join(Enum.reject([where(list, parent), parent.title], &is_nil/1), " / ")
    end
  end

  attr :list, :map, required: true
  attr :page, :map, required: true
  attr :now, :any, required: true
  attr :where, :string, default: nil
  slot :before
  slot :menu

  defp row(assigns) do
    ~H"""
    <div class="relative flex items-center gap-2 rounded-lg px-1.5 py-2 transition-colors hover:bg-muted/40 has-[[data-state=open]]:z-20">
      {render_slot(@before)}
      <.paper_picture content={@page.content} />
      <div class="ml-1.5 min-w-0 flex-1">
        <p :if={@where} class="truncate text-2xs text-muted-foreground">{@where}</p>
        <.link
          navigate={Things.path(:pages, @list.base, @page)}
          class="block truncate text-sm font-semibold after:absolute after:inset-0 focus-visible:outline-none focus-visible:after:rounded-lg focus-visible:after:ring-2 focus-visible:after:ring-ring"
        >
          {@page.title}
        </.link>
        <p class="truncate text-muted-caption">{excerpt(@page.content) || "Nothing here yet"}</p>
      </div>
      <span class="hidden shrink-0 text-xs text-muted-foreground sm:inline">
        {since(@page.updated_at, @now)}
      </span>
      <.thing_menu list={@list} thing={@page}>{render_slot(@menu)}</.thing_menu>
    </div>
    """
  end
end
