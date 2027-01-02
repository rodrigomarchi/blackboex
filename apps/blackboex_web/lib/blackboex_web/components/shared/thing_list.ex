defmodule BlackboexWeb.Components.Shared.ThingList do
  @moduledoc """
  The screen of a list, from `@list` of `BlackboexWeb.Hooks.ThingList`: the header, the search,
  the filters, the order, the cards, the pages and the dialogs. An empty list shows where to start.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.ConfirmDialog
  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Modal
  import BlackboexWeb.Components.Shared.EmptyState
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.ItemPicker
  import BlackboexWeb.Components.Shared.Page
  import BlackboexWeb.Components.Shared.Pager
  import BlackboexWeb.Components.Shared.PillLink
  import BlackboexWeb.Components.Shared.StartPoints
  import BlackboexWeb.Components.UI.FieldLabel
  import BlackboexWeb.Components.UI.InlineInput
  import BlackboexWeb.Components.UI.InlineSelect

  alias BlackboexWeb.Areas
  alias BlackboexWeb.Hooks.ThingList

  attr :list, :map, required: true
  slot :card, doc: "a `<.thing_card>`, with the thing as `:let`"
  slot :body, doc: "in place of the cards"
  slot :start, doc: "another way to start, when the list is empty"

  @spec thing_list(map()) :: Phoenix.LiveView.Rendered.t()
  def thing_list(assigns) do
    ~H"""
    <.page_header
      icon={@list.area.icon}
      icon_class={"text-#{@list.area.color}"}
      title={@list.area.title}
    >
      <:actions>
        <.button
          :if={@list.allowed.create and !@list.empty?}
          variant="primary"
          size="sm"
          navigate={"#{@list.base}/new"}
          data-testid="list-new"
        >
          <.icon name="hero-plus" class="size-4" /> New {@list.area.one}
        </.button>
      </:actions>
    </.page_header>

    <.page>
      <.start_points
        :if={@list.empty? and @list.allowed.create}
        kind={@list.kind}
        base={@list.base}
      >
        {render_slot(@start)}
      </.start_points>
      <.empty_state
        :if={@list.empty? and !@list.allowed.create}
        icon={@list.area.icon}
        icon_class={"text-#{@list.area.color}"}
        title={"No #{Areas.many(@list.area)} yet"}
        description="Who can edit this project can make the first one."
      />

      <.toolbar :if={!@list.empty?} list={@list} />

      <.empty_state
        :if={!@list.empty? and @list.things == []}
        icon="hero-magnifying-glass"
        title="Nothing matches"
        description="Try another word, or see all of them."
      >
        <:actions>
          <.button variant="outline" patch={@list.base}>See all</.button>
        </:actions>
      </.empty_state>

      {if @list.things != [], do: render_slot(@body)}
      <div
        :if={@card != [] and @list.things != []}
        class="grid grid-cols-1 gap-5 md:grid-cols-2 xl:grid-cols-3"
      >
        <%= for thing <- @list.things do %>
          {render_slot(@card, thing)}
        <% end %>
      </div>

      <.pager
        page={@list.view.page}
        pages={@list.pages}
        path={&ThingList.path(@list, page: &1)}
      />
      <.list_dialog dialog={@list.dialog} one={@list.area.one} />
    </.page>
    """
  end

  attr :list, :map, required: true

  defp toolbar(assigns) do
    ~H"""
    <div class="flex flex-wrap items-center gap-x-4 gap-y-3">
      <form
        id="list-view"
        phx-change="list:view"
        phx-submit="list:view"
        class="flex w-full min-w-0 items-center gap-2 sm:w-auto sm:flex-1"
      >
        <div class="relative min-w-40 max-w-sm flex-1">
          <.icon
            name="hero-magnifying-glass-mini"
            class="pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-muted-foreground"
          />
          <.inline_input
            type="search"
            name="q"
            value={@list.view.q}
            placeholder={"Search #{Areas.many(@list.area)}"}
            aria-label={"Search #{Areas.many(@list.area)}"}
            autocomplete="off"
            phx-debounce="200"
            class="h-9 pl-9"
          />
        </div>
        <.inline_select
          :if={@list.sorts != []}
          name="sort"
          value={@list.view.sort}
          options={@list.sorts}
          aria-label="Order"
          class="h-9 w-auto py-0"
        />
      </form>
      <nav :if={@list.filters != []} class="flex flex-wrap gap-1" aria-label="Filters">
        <.pill_link
          :for={filter <- [%{key: nil, label: "All", count: nil} | @list.filters]}
          patch={ThingList.path(@list, show: filter.key)}
          label={filter.label}
          count={filter.count}
          current={@list.view.show == filter.key}
          data-filter={filter.key || "all"}
        />
      </nav>
    </div>
    """
  end

  attr :dialog, :map, required: true
  attr :one, :string, required: true

  defp list_dialog(%{dialog: %{verb: :delete}} = assigns) do
    ~H"""
    <.confirm_dialog
      title={"Delete #{@dialog.name}?"}
      description={@dialog.warning}
      variant={:danger}
      confirm_label={"Delete #{@one}"}
      on_confirm={JS.push("list:delete")}
    />
    """
  end

  defp list_dialog(%{dialog: %{verb: :rename}} = assigns) do
    ~H"""
    <.modal show on_close="list:close" title={"Rename this #{@one}"}>
      <form id="list-rename" phx-submit="list:rename" class="space-y-5">
        <div>
          <.field_label for="list-rename-name">Name</.field_label>
          <.inline_input
            id="list-rename-name"
            name="name"
            value={@dialog.name}
            autocomplete="off"
            phx-mounted={JS.focus()}
          />
          <p :if={@dialog.error} class="mt-1.5 text-xs text-destructive" role="alert">
            {@dialog.error}
          </p>
        </div>
        <div class="flex justify-end gap-2">
          <.button type="button" variant="outline" phx-click="list:close">Cancel</.button>
          <.button type="submit" variant="primary">Rename</.button>
        </div>
      </form>
    </.modal>
    """
  end

  defp list_dialog(%{dialog: %{verb: :move}} = assigns) do
    ~H"""
    <.modal show on_close="list:close" title={"Move #{@dialog.name}"}>
      <p class="mb-4 text-muted-description">
        To which project? Its history goes with it, and who has a link to it needs the new one.
      </p>
      <.hint :if={@dialog.error} tone="error" class="mb-4" role="alert">{@dialog.error}</.hint>
      <p :if={@dialog.projects == []} class="text-sm" data-role="no-project">
        There is no other project that you can change.
      </p>
      <.item_picker
        :if={@dialog.projects != []}
        id="list-move"
        items={@dialog.projects}
        search={@dialog.search}
        placeholder="Search projects"
        icon="hero-folder"
        on_search="list:search"
        on_pick="list:move"
      />
    </.modal>
    """
  end

  defp list_dialog(assigns), do: ~H""
end
