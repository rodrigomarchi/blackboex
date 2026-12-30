defmodule BlackboexWeb.TableLive.Index do
  @moduledoc "The tables of a project: what each one keeps and how many rows it has."
  use BlackboexWeb, :live_view

  on_mount {BlackboexWeb.Hooks.ConfirmDialog, BlackboexWeb.TableLive.Helpers}

  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.Shared.LinkTile
  import BlackboexWeb.Components.Shared.Panel
  import BlackboexWeb.Components.Tables.TableFormat
  import BlackboexWeb.TableLive.Helpers

  alias Blackboex.Tables
  alias BlackboexWeb.TableLive.Starters

  @impl true
  def mount(_params, _session, socket) do
    base = project_path(socket.assigns.current_scope, "/tables")
    {:ok, socket |> assign(page_title: "Tables", base: base, starters: Starters.all()) |> load()}
  end

  @impl true
  def handle_event("delete_table", %{"id" => id}, socket) do
    {:noreply,
     with_table(socket, id, fn table ->
       {:ok, _table} = Tables.delete(table)
       socket |> put_flash(:info, "#{table.name} deleted.") |> load()
     end)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header icon="hero-table-cells" icon_class="text-accent-teal" title="Tables">
      <:actions>
        <.button
          :if={@tables != []}
          variant="primary"
          size="sm"
          navigate={"#{@base}/new"}
          data-testid="table-new"
        >
          <.icon name="hero-plus" class="size-4" /> New table
        </.button>
      </:actions>
    </.page_header>

    <.page>
      <.no_tables :if={@tables == []} base={@base} starters={@starters} />

      <div :if={@tables != []} class="grid gap-4 md:grid-cols-2 xl:grid-cols-3">
        <.table_card :for={table <- @tables} table={table} base={@base} rows={@counts[table.id] || 0} />
      </div>

      <.confirm_dialog
        :if={@confirm}
        title={@confirm.title}
        description={@confirm.description}
        variant={@confirm.variant}
        confirm_label={@confirm.confirm_label}
        on_confirm={JS.push(@confirm.event, value: @confirm.meta)}
      />
    </.page>
    """
  end

  attr :table, :map, required: true
  attr :base, :string, required: true
  attr :rows, :integer, required: true

  defp table_card(assigns) do
    ~H"""
    <.panel
      class="relative flex flex-col gap-4 transition-colors hover:border-accent-teal"
      data-role="table-card"
      data-id={@table.id}
    >
      <div class="flex items-start gap-3">
        <.icon_badge icon="hero-table-cells" color="accent-teal" size="md" />
        <div class="min-w-0 flex-1">
          <.link
            navigate={"#{@base}/#{@table.id}"}
            class="block truncate text-sm font-semibold after:absolute after:inset-0"
          >
            {@table.name}
          </.link>
          <p class="line-clamp-2 text-muted-caption">
            {@table.description || "#{length(@table.columns)} columns"}
          </p>
        </div>
        <div class="text-right">
          <p class="text-lg font-semibold leading-tight tabular-nums" data-role="row-count">
            {@rows}
          </p>
          <p class="text-2xs text-muted-foreground">{if @rows == 1, do: "row", else: "rows"}</p>
        </div>
      </div>
      <.column_chips columns={@table.columns} />
      <div class="relative z-10 mt-auto flex items-center justify-end gap-1 self-end">
        <.button
          variant="ghost-muted"
          size="icon-sm"
          navigate={"#{@base}/#{@table.id}/columns"}
          title="Edit columns"
          aria-label="Edit columns"
        >
          <.icon name="hero-view-columns" class="size-4" />
        </.button>
        <.button
          variant="ghost-muted"
          size="icon-sm"
          phx-click="request_confirm"
          phx-value-action="delete_table"
          phx-value-id={@table.id}
          phx-value-name={@table.name}
          phx-value-rows={rows_text(@rows)}
          title="Delete"
          aria-label="Delete"
          class="hover:text-destructive"
        >
          <.icon name="hero-trash" class="size-4" />
        </.button>
      </div>
    </.panel>
    """
  end

  attr :base, :string, required: true
  attr :starters, :list, required: true

  defp no_tables(assigns) do
    ~H"""
    <div class="mx-auto max-w-3xl py-10" data-role="tables-empty">
      <h2 class="text-2xl font-semibold tracking-tight">Keep data in your project</h2>
      <p class="mt-2 max-w-xl text-sm text-muted-foreground">
        Flows, agents and APIs read and write the same tables, and you see every row here. Pick a
        starting point:
      </p>
      <div class="mt-8 grid gap-3 sm:grid-cols-2">
        <.link_tile
          :for={starter <- @starters}
          navigate={"#{@base}/new?from=#{starter.id}"}
          title={starter.name}
          description={starter.description}
        >
          <:media>
            <.icon_badge icon={starter.icon} color={starter.color} size="md" />
          </:media>
        </.link_tile>
      </div>
      <.link navigate={"#{@base}/new"} class="link-primary mt-5 inline-block">
        Or choose your own columns
      </.link>
    </div>
    """
  end

  defp load(socket) do
    project_id = socket.assigns.current_scope.project.id
    assign(socket, tables: Tables.list(project_id), counts: Tables.row_counts(project_id))
  end
end
