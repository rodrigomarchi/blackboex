defmodule BlackboexWeb.TableLive.Show do
  @moduledoc """
  The rows of a table: search, conditions, order, and a panel at the side to add, change or
  delete a row, to import a CSV file, or to see how flows and APIs use the table.

  All of what the page shows is in its URL: `q`, `filters`, `sort`, `page`, and `open`, which is
  `new`, `import`, `use` or the id of a row. Refreshes by itself, because flows also write rows.
  """
  use BlackboexWeb, :live_view

  on_mount {BlackboexWeb.Hooks.ConfirmDialog, BlackboexWeb.TableLive.Helpers}

  import BlackboexWeb.Components.Badge
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.Pager
  import BlackboexWeb.Components.Tables.DataGrid
  import BlackboexWeb.Components.Tables.FilterRows
  import BlackboexWeb.Components.Tables.TableDrawers
  import BlackboexWeb.Components.UI.InlineInput
  import BlackboexWeb.TableLive.Helpers

  alias Blackboex.Files
  alias Blackboex.Tables
  alias BlackboexWeb.Components.Shared.ValueField
  alias BlackboexWeb.FileUploads
  alias BlackboexWeb.UploadToMemory
  alias Plug.Conn.Query

  @page_size 50
  @refresh_ms 15_000
  @max_file 5_000_000

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    scope = socket.assigns.current_scope
    base = project_path(scope, "/tables")

    {:ok,
     socket
     |> assign(base: base, table: nil)
     |> with_table(id, fn table ->
       if connected?(socket), do: :timer.send_interval(@refresh_ms, :refresh)

       socket
       |> assign(
         page_title: table.name,
         base: base,
         path: "#{base}/#{table.id}",
         table: table,
         open: nil,
         row: nil,
         values: %{},
         errors: %{},
         import_error: nil
       )
       |> allow_upload(:csv,
         accept: ~w(.csv),
         max_entries: 1,
         max_file_size: @max_file,
         writer: &UploadToMemory.writer/3
       )
       |> FileUploads.allow_fields(file_fields(table), table.project_id)
     end)}
  end

  @impl true
  def handle_params(_params, _uri, %{assigns: %{table: nil}} = socket), do: {:noreply, socket}

  def handle_params(params, _uri, socket) do
    view = %{
      path: socket.assigns.path,
      search: if(is_binary(params["q"]), do: params["q"], else: ""),
      filters: read_filters(params["filters"], socket.assigns.table.columns),
      sort: read_sort(params["sort"]),
      page: read_page(params["page"])
    }

    {:noreply, socket |> assign(view: view) |> load() |> open(params["open"])}
  end

  @impl true
  def handle_info(:refresh, socket), do: {:noreply, load(socket)}

  # ── What the page shows ──────────────────────────────────────

  @impl true
  def handle_event("search", %{"q" => search}, socket),
    do: {:noreply, go(socket, search: search, page: 1)}

  def handle_event("add_filter", _params, socket) do
    %{view: %{filters: filters}, table: table} = socket.assigns
    {:noreply, go(socket, filters: filters ++ [new_filter(table.columns, filters)])}
  end

  def handle_event("filter", %{"filters" => params}, socket) do
    %{view: %{filters: before}, table: table} = socket.assigns
    {:noreply, go(socket, filters: from_params(params, table.columns, before), page: 1)}
  end

  def handle_event("remove_filter", %{"index" => index}, socket) do
    filters = List.delete_at(socket.assigns.view.filters, String.to_integer(index))
    {:noreply, go(socket, filters: filters, page: 1)}
  end

  def handle_event("close", _params, socket), do: {:noreply, go(socket, open: nil)}

  # ── Rows ─────────────────────────────────────────────────────

  def handle_event("change_row", params, socket) do
    errors = ValueField.errors_after_change(socket.assigns.errors, params)
    {:noreply, assign(socket, values: typed(socket, params), errors: errors)}
  end

  def handle_event("remove_file", %{"name" => name}, socket),
    do: {:noreply, assign(socket, values: Map.put(socket.assigns.values, name, nil))}

  def handle_event("save_row", params, %{assigns: assigns} = socket) do
    values = typed(socket, params)

    with {:ok, data} <- ValueField.from_inputs(assigns.table.columns, values),
         {:ok, uploads} <- FileUploads.read_fields(socket, file_fields(assigns.table)),
         {:ok, row} <- save_with_files(socket, data, uploads) do
      message = if assigns.row, do: "Row saved.", else: "Row added."
      {:noreply, socket |> put_flash(:info, message) |> load() |> go(open: row.id)}
    else
      {:error, :not_found} -> {:noreply, row_gone(socket)}
      {:error, errors} -> {:noreply, assign(socket, values: values, errors: errors)}
    end
  end

  def handle_event("delete_row", %{"id" => id}, socket) do
    case Tables.delete_row(socket.assigns.table, id) do
      {:ok, _row} -> {:noreply, socket |> put_flash(:info, "Row deleted.") |> go(open: nil)}
      {:error, :not_found} -> {:noreply, row_gone(socket)}
    end
  end

  # ── Files ────────────────────────────────────────────────────

  def handle_event("choose_file", _params, socket),
    do: {:noreply, assign(socket, import_error: nil)}

  def handle_event("cancel_file", params, socket),
    do: {:noreply, FileUploads.cancel(socket, params)}

  def handle_event("import", _params, socket) do
    table = socket.assigns.table

    result =
      consume_uploaded_entries(socket, :csv, fn %{content: content}, _entry ->
        {:ok, Tables.import_csv(table, content)}
      end)

    case result do
      [{:ok, count}] ->
        message = "#{rows_text(count)} imported."
        {:noreply, socket |> put_flash(:info, message) |> go(open: nil, page: 1)}

      [{:error, message}] ->
        {:noreply, assign(socket, import_error: "Nothing was imported. #{message}.")}

      [] ->
        {:noreply, assign(socket, import_error: "Choose a file first.")}
    end
  end

  # ── Render ───────────────────────────────────────────────────

  @impl true
  def render(%{table: nil} = assigns), do: ~H""

  def render(assigns) do
    ~H"""
    <.page_header title={@table.name} back_path={@base} back_label="All tables">
      <:badge>
        <.badge variant="secondary" size="xs">{rows_text(@total)}</.badge>
      </:badge>
      <:actions>
        <.button variant="ghost-muted" size="sm" patch={page_url(@view, open: "use")}>
          <.icon name="hero-bolt" class="size-4" /> Use it
        </.button>
        <.button variant="ghost-muted" size="sm" patch={page_url(@view, open: "import")}>
          <.icon name="hero-arrow-up-tray" class="size-4" /> Import
        </.button>
        <.button variant="ghost-muted" size="sm" href={"#{@path}/export"} data-testid="table-export">
          <.icon name="hero-arrow-down-tray" class="size-4" /> Export
        </.button>
        <.button variant="ghost-muted" size="sm" navigate={"#{@path}/columns"}>
          <.icon name="hero-view-columns" class="size-4" /> Columns
        </.button>
        <.button
          variant="primary"
          size="sm"
          patch={page_url(@view, open: "new")}
          data-testid="row-new"
        >
          <.icon name="hero-plus" class="size-4" /> New row
        </.button>
      </:actions>
    </.page_header>

    <div class="flex min-h-0 flex-1">
      <div class="flex min-w-0 flex-1 flex-col">
        <div :if={!@empty?} class="space-y-3 border-b bg-card px-4 py-3">
          <div class="flex items-center gap-3">
            <form id="table-search" phx-change="search" phx-submit="search" class="relative w-72">
              <.icon
                name="hero-magnifying-glass"
                class="absolute left-3 top-2.5 size-4 text-muted-foreground"
              />
              <.inline_input
                type="search"
                name="q"
                value={@view.search}
                placeholder="Search in every column"
                aria-label="Search"
                autocomplete="off"
                phx-debounce="250"
                class="pl-9"
              />
            </form>
            <.button variant="outline" size="sm" phx-click="add_filter">
              <.icon name="hero-funnel" class="size-4" /> Add condition
            </.button>
            <p :if={@found != @total} class="ml-auto text-xs text-muted-foreground" data-role="found">
              {rows_text(@found)} of {@total}
            </p>
          </div>
          <form :if={@view.filters != []} id="table-filters" phx-change="filter" phx-submit="filter">
            <.filter_rows columns={@table.columns} filters={@view.filters} on_remove="remove_filter" />
          </form>
          <.hint :if={@error} tone="error">{@error}</.hint>
        </div>

        <.empty_state
          :if={@empty?}
          icon="hero-table-cells"
          icon_class="text-accent-teal"
          title="No rows yet"
          description={
            @table.description || "Add the first one, bring a CSV file, or let a flow write here."
          }
          class="m-6 flex-1"
        >
          <:actions>
            <div class="flex gap-2">
              <.button variant="primary" patch={page_url(@view, open: "new")}>
                <.icon name="hero-plus" class="size-4" /> New row
              </.button>
              <.button variant="outline" patch={page_url(@view, open: "import")}>
                <.icon name="hero-arrow-up-tray" class="size-4" /> Import CSV
              </.button>
              <.button variant="outline" patch={page_url(@view, open: "use")}>
                <.icon name="hero-bolt" class="size-4" /> Use it in a flow
              </.button>
            </div>
          </:actions>
        </.empty_state>

        <.data_grid
          :if={@rows != []}
          id="table-rows"
          class="flex-1"
          columns={@table.columns}
          rows={@rows}
          sort={@view.sort}
          selected={@row && @row.id}
          sort_path={&page_url(@view, sort: next_sort(@view.sort, &1), page: 1)}
          row_path={&page_url(@view, open: &1.id)}
        />
        <.empty_state
          :if={@rows == [] and !@empty? and !@error}
          compact
          class="flex-1 pt-16"
          title="No row matches."
        />

        <.pager page={@view.page} pages={@pages} path={&page_url(@view, page: &1)} />
      </div>

      <.row_drawer
        :if={@open in [:new, :row]}
        table={@table}
        row={@row}
        values={@values}
        errors={@errors}
        uploads={@uploads}
      />
      <.import_drawer
        :if={@open == :import}
        table={@table}
        upload={@uploads.csv}
        error={@import_error}
      />
      <.use_drawer
        :if={@open == :use}
        table={@table}
        flows_path={project_path(@current_scope, "/flows")}
      />
    </div>

    <.confirm_dialog
      :if={@confirm}
      title={@confirm.title}
      description={@confirm.description}
      variant={@confirm.variant}
      confirm_label={@confirm.confirm_label}
      on_confirm={JS.push(@confirm.event, value: @confirm.meta)}
    />
    """
  end

  # ── Data ─────────────────────────────────────────────────────

  defp load(%{assigns: %{table: table, view: %{page: page} = view}} = socket) do
    query = [search: view.search, filters: Enum.filter(view.filters, &complete?/1)]
    {:ok, total} = Tables.count_rows(table)

    {rows, found, error} =
      with {:ok, found} <- Tables.count_rows(table, query),
           options = [sort: view.sort, limit: @page_size, offset: (page - 1) * @page_size],
           {:ok, rows} <- Tables.list_rows(table, query ++ options) do
        {rows, found, nil}
      else
        {:error, errors} -> {[], 0, "Check the conditions: " <> errors["base"] <> "."}
      end

    assign(socket,
      rows: rows,
      total: total,
      found: found,
      error: error,
      empty?: total == 0,
      pages: max(ceil(found / @page_size), 1)
    )
  end

  defp open(%{assigns: %{table: table}} = socket, name),
    do: socket |> FileUploads.clear_fields(file_fields(table)) |> show_panel(name)

  defp show_panel(socket, name) when name in ~w(import use),
    do: assign(socket, open: %{"import" => :import, "use" => :use}[name], row: nil)

  defp show_panel(socket, "new"),
    do: assign(socket, open: :new, row: nil, values: %{}, errors: %{})

  defp show_panel(socket, nil), do: assign(socket, open: nil, row: nil)

  defp show_panel(socket, id) do
    case Tables.get_row(socket.assigns.table, id) do
      nil -> row_gone(socket)
      row -> assign(socket, open: :row, row: row, values: row.data, errors: %{})
    end
  end

  defp row_gone(socket),
    do: socket |> put_flash(:error, "This row no longer exists.") |> go(open: nil)

  defp file_fields(table),
    do:
      for(
        %{type: "file", name: name} <- table.columns,
        do: %{name: name, kinds: [], max_files: 1}
      )

  # The form only sends texts. The files that the row has are already here
  defp typed(%{assigns: %{table: table, values: values}}, params) do
    names = Enum.map(file_fields(table), & &1.name)
    Map.merge(params["row"] || %{}, Map.take(values, names))
  end

  # The row needs the files to exist. When it is wrong, nothing is saved
  defp save_with_files(%{assigns: %{table: table, row: row}} = socket, data, uploads) do
    FileUploads.store_fields(socket, uploads, fn stored ->
      references = for {name, [file]} <- stored, into: %{}, do: {name, Files.reference(file)}
      save_row(table, row, Map.merge(data, references))
    end)
  end

  defp save_row(table, nil, data), do: Tables.insert_row(table, data)
  defp save_row(table, row, data), do: Tables.update_row(table, row.id, data)

  # ── URL ──────────────────────────────────────────────────────

  defp go(socket, changes), do: push_patch(socket, to: page_url(socket.assigns.view, changes))

  defp page_url(view, changes) do
    view = Map.merge(view, Map.new(changes))

    query =
      %{
        "q" => view.search,
        "filters" => view.filters |> Enum.with_index() |> Map.new(fn {f, i} -> {i, f} end),
        "sort" => write_sort(view.sort),
        "page" => if(view.page > 1, do: view.page),
        "open" => view[:open]
      }
      |> Map.reject(fn {_name, value} -> value in [nil, "", %{}] end)

    if query == %{}, do: view.path, else: "#{view.path}?#{Query.encode(query)}"
  end

  defp read_filters(%{} = params, columns) do
    filters =
      for {index, %{"column" => name} = filter} <- params,
          {position, ""} <- [Integer.parse(index)],
          Enum.any?(columns, &(&1.name == name)),
          filter["operator"] in Tables.operators(),
          do: {position, Map.take(filter, ~w(column operator value))}

    filters |> Enum.sort_by(&elem(&1, 0)) |> Enum.map(&elem(&1, 1))
  end

  defp read_filters(_none, _columns), do: []

  defp read_sort("-" <> name), do: {:desc, name}
  defp read_sort(name) when is_binary(name) and name != "", do: {:asc, name}
  defp read_sort(_none), do: nil

  defp write_sort({:desc, name}), do: "-" <> name
  defp write_sort({:asc, name}), do: name
  defp write_sort(nil), do: nil

  # Up, down, and then as it was
  defp next_sort({:asc, name}, name), do: {:desc, name}
  defp next_sort({:desc, name}, name), do: nil
  defp next_sort(_sort, name), do: {:asc, name}
end
