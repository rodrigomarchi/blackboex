defmodule BlackboexWeb.TableLive.Index do
  @moduledoc "The tables of a project: their columns, the last rows and how many there are."
  use BlackboexWeb, :live_view

  on_mount {BlackboexWeb.Hooks.ThingList, :tables}
  @behaviour BlackboexWeb.Hooks.ThingList

  import BlackboexWeb.Components.Shared.ThingCard
  import BlackboexWeb.Components.Shared.ThingList
  import BlackboexWeb.Components.Tables.TableFormat, only: [table_picture: 1]
  import BlackboexWeb.Components.DropdownMenu, only: [menu_item: 1]
  import BlackboexWeb.TableLive.Helpers

  alias Blackboex.Tables

  @preview_rows 3

  @impl BlackboexWeb.Hooks.ThingList
  def list(:tables, scope), do: Tables.list(scope.project.id)

  @impl BlackboexWeb.Hooks.ThingList
  def details(tables, scope) do
    %{
      rows: Tables.newest_rows(tables, @preview_rows),
      counts: Tables.row_counts(scope.project.id)
    }
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <.thing_list list={@list}>
      <:card :let={table}>
        <.thing_card list={@list} thing={table} path={"#{@list.base}/#{table.id}"}>
          <:preview>
            <.table_picture columns={table.columns} rows={@list.details.rows[table.id] || []} />
          </:preview>
          <:subtitle>{table.description}</:subtitle>
          <:menu>
            <.menu_item
              :if={@list.allowed.update}
              icon="hero-view-columns-mini"
              navigate={"#{@list.base}/#{table.id}/columns"}
            >
              Edit columns
            </.menu_item>
          </:menu>
          <:footer>
            <span class="tabular-nums" data-role="row-count">
              {rows_text(@list.details.counts[table.id] || 0)}
            </span>
            <span class="ml-auto tabular-nums">{columns_text(length(table.columns))}</span>
          </:footer>
        </.thing_card>
      </:card>
    </.thing_list>
    """
  end
end
