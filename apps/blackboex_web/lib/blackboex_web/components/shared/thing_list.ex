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
  import BlackboexWeb.Components.Shared.Page
  import BlackboexWeb.Components.Shared.Pager
  import BlackboexWeb.Components.Shared.StartPoints
  import BlackboexWeb.Components.UI.FieldLabel
  import BlackboexWeb.Components.UI.InlineInput
  import BlackboexWeb.Components.UI.InlineSelect

  alias BlackboexWeb.Areas
  alias BlackboexWeb.Hooks.ThingList

  attr :list, :map, required: true
  slot :actions, doc: "more buttons of the header"
  slot :card, required: true, doc: "a `<.thing_card>`, with the thing as `:let`"

  @spec thing_list(map()) :: Phoenix.LiveView.Rendered.t()
  def thing_list(assigns) do
    ~H"""
    <.page_header
      icon={@list.area.icon}
      icon_class={"text-#{@list.area.color}"}
      title={@list.area.title}
    >
      <:actions>
        {render_slot(@actions)}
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
        path={"#{@list.base}/new"}
      />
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

      <div :if={@list.things != []} class="grid gap-5 md:grid-cols-2 xl:grid-cols-3">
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
        class="flex min-w-0 flex-1 items-center gap-2"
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
          name="sort"
          value={@list.view.sort}
          options={ThingList.sorts()}
          aria-label="Order"
          class="h-9 w-auto py-0"
        />
      </form>
      <nav :if={@list.filters != []} class="flex flex-wrap gap-1" aria-label="Filters">
        <.filter_pill list={@list} key={nil} label="All" />
        <.filter_pill
          :for={filter <- @list.filters}
          list={@list}
          key={filter.key}
          label={filter.label}
          count={filter.count}
        />
      </nav>
    </div>
    """
  end

  attr :list, :map, required: true
  attr :key, :any, required: true, doc: "`nil` for all of them"
  attr :label, :string, required: true
  attr :count, :integer, default: nil

  defp filter_pill(assigns) do
    ~H"""
    <.link
      patch={ThingList.path(@list, show: @key)}
      aria-current={if @list.view.show == @key, do: "true"}
      data-filter={@key || "all"}
      class={[
        "inline-flex h-8 items-center gap-1.5 rounded-full border px-3 text-xs transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring",
        if(@list.view.show == @key,
          do: "border-primary bg-primary/10 text-foreground",
          else: "border-transparent text-muted-foreground hover:bg-muted/50 hover:text-foreground"
        )
      ]}
    >
      {@label} <span :if={@count} class="tabular-nums opacity-70">{@count}</span>
    </.link>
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
            maxlength="200"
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

  defp list_dialog(assigns), do: ~H""
end
