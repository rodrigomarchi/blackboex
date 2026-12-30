defmodule BlackboexWeb.TableLive.Edit do
  @moduledoc "Creates a table, or changes its columns, with a preview of how the rows will look."
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Shared.FormSection
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.Panel
  import BlackboexWeb.Components.Tables.ColumnEditor
  import BlackboexWeb.Components.Tables.DataGrid
  import BlackboexWeb.Components.Tables.TableFormat, only: [column_label: 1]
  import BlackboexWeb.TableLive.Helpers

  alias Blackboex.Tables
  alias Blackboex.Tables.DataTable
  alias BlackboexWeb.TableLive.Starters

  @blank %{"name" => "", "type" => "text", "_unused_name" => ""}

  @impl true
  def mount(params, _session, socket) do
    scope = socket.assigns.current_scope
    socket = assign(socket, base: project_path(scope, "/tables"))

    case socket.assigns.live_action do
      :new ->
        table = %DataTable{organization_id: scope.organization.id, project_id: scope.project.id}
        {:ok, start(socket, table, starter_params(Starters.get(params["from"])))}

      :edit ->
        {:ok, with_table(socket, params["id"], &start(socket, &1, table_params(&1)))}
    end
  end

  # ── Events ───────────────────────────────────────────────────

  @impl true
  def handle_event("validate", %{"table" => params}, socket),
    do: {:noreply, put_params(socket, from_form(params))}

  def handle_event("add_column", _params, socket),
    do: {:noreply, change_columns(socket, &(&1 ++ [@blank]))}

  def handle_event("remove_column", %{"index" => index}, socket),
    do: {:noreply, change_columns(socket, &List.delete_at(&1, String.to_integer(index)))}

  def handle_event("move_column", %{"index" => index, "to" => to}, socket) do
    [index, to] = Enum.map([index, to], &String.to_integer/1)
    {:noreply, change_columns(socket, &Enum.slide(&1, index, to))}
  end

  def handle_event("save", %{"table" => params}, socket) do
    socket = put_params(socket, from_form(params))
    %{table: table, params: params, base: base, current_scope: scope} = socket.assigns

    result =
      if table.id,
        do: Tables.update(table, params),
        else: Tables.create(scope.project, params)

    case result do
      {:ok, saved} ->
        {:noreply,
         socket
         |> put_flash(:info, if(table.id, do: "Table saved.", else: "Table created."))
         |> push_navigate(to: "#{base}/#{saved.id}")}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset, as: :table))}
    end
  end

  # ── Render ───────────────────────────────────────────────────

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header
      title={if @table.id, do: "Columns of #{@table.name}", else: "New table"}
      back_path={@back}
      back_label="Back"
    >
      <:actions>
        <.button variant="outline" size="sm" navigate={@back}>Cancel</.button>
        <.button
          variant="primary"
          size="sm"
          type="submit"
          form="table-form"
          data-testid="table-save"
        >
          {if @table.id, do: "Save changes", else: "Create table"}
        </.button>
      </:actions>
    </.page_header>
    <.page>
      <.form
        for={@form}
        id="table-form"
        phx-change="validate"
        phx-submit="save"
        autocomplete="off"
      >
        <.panel variant="divided" padding="none">
          <.form_section title="Table" icon="hero-table-cells" icon_class="text-accent-teal">
            <.input
              field={@form[:name]}
              label="Name"
              placeholder="Customers"
              phx-debounce="300"
            />
            <.input
              field={@form[:description]}
              label="What it keeps"
              placeholder="Agents read this to know when to use the table"
              phx-debounce="300"
            />
            <.hint :if={@table.id}>
              In code its name is always <code class="font-mono text-foreground">{@table.slug}</code>.
            </.hint>
          </.form_section>
          <.form_section title="Columns" icon="hero-view-columns" icon_class="text-accent-violet">
            <div class="mb-3 space-y-1.5">
              <.hint :for={message <- column_errors(@form)} tone="error">{message}</.hint>
              <.hint :if={@removed != []} tone="warning">
                {Enum.map_join(@removed, ", ", &column_label/1)}: the values go away when you save.
              </.hint>
            </div>
            <.column_editor form={@form} />
          </.form_section>
        </.panel>
      </.form>

      <section :if={@preview != []}>
        <p class="mb-2 text-xs font-medium text-muted-foreground">How it looks</p>
        <.panel padding="none" class="overflow-hidden" data-role="preview">
          <.data_grid id="table-preview" columns={@preview} rows={@samples} />
        </.panel>
      </section>
    </.page>
    """
  end

  # ── Data ─────────────────────────────────────────────────────

  defp start(socket, table, params) do
    base = socket.assigns.base

    socket
    |> assign(
      page_title: if(table.id, do: "Columns", else: "New table"),
      table: table,
      back: if(table.id, do: "#{base}/#{table.id}", else: base)
    )
    |> put_params(params)
  end

  defp starter_params(nil), do: %{"name" => "", "columns" => [@blank], "_unused_name" => ""}
  defp starter_params(starter), do: %{"name" => starter.name, "columns" => starter.columns}

  defp table_params(table) do
    columns =
      for column <- table.columns do
        %{
          "id" => column.id,
          "name" => column.name,
          "type" => column.type,
          "required" => column.required,
          "unique" => column.unique,
          "options" => column.options
        }
      end

    %{"name" => table.name, "description" => table.description, "columns" => columns}
  end

  defp put_params(socket, params) do
    table = socket.assigns.table
    changeset = Tables.change(table, params)
    kept = for %{"id" => id} <- params["columns"], do: id
    columns = changeset |> Ecto.Changeset.get_embed(:columns, :struct) |> Enum.filter(& &1.name)

    assign(socket,
      params: params,
      form: to_form(changeset, as: :table),
      removed: for(column <- table.columns, column.id not in kept, do: column.name),
      preview: columns,
      samples: for(index <- 0..1, do: %{id: "sample-#{index}", data: sample(columns, index)})
    )
  end

  defp change_columns(%{assigns: %{params: params}} = socket, fun),
    do: put_params(socket, Map.update!(params, "columns", fun))

  # The form sends the columns as a map of their positions
  defp from_form(params) do
    columns =
      (params["columns"] || %{})
      |> Enum.sort_by(fn {index, _column} -> String.to_integer(index) end)
      |> Enum.map(fn {_index, column} -> from_column(column) end)

    Map.put(params, "columns", columns)
  end

  defp from_column(column) do
    column
    |> Map.update("name", "", &code_name/1)
    |> Map.update("options", [], &String.split(&1, ",", trim: true))
  end

  # "Data de criação" is "data_de_criacao"
  defp code_name(name) do
    name
    |> String.normalize(:nfd)
    |> String.replace(~r/\p{Mn}/u, "")
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9]+/, "_")
    |> String.trim("_")
  end

  # The errors of one column are next to it. These are about all of them
  defp column_errors(form),
    do: for({:columns, {message, _opts}} <- form.source.errors, do: message)

  defp sample(columns, index),
    do: Map.new(columns, &{&1.name, sample_value(&1, index)})

  defp sample_value(%{type: "number"}, index), do: Enum.at([42, 128.5], index)
  defp sample_value(%{type: "boolean"}, index), do: index == 0
  defp sample_value(%{type: "date"}, index), do: Enum.at(~w(2026-03-14 2026-04-02), index)
  defp sample_value(%{type: "json"}, index), do: %{"id" => index + 1}

  defp sample_value(%{type: "datetime"}, index),
    do: Enum.at(~w(2026-03-14T09:30:00Z 2026-04-02T17:05:00Z), index)

  defp sample_value(%{type: "choice", options: []}, _index), do: nil

  defp sample_value(%{type: "choice", options: options}, index),
    do: Enum.at(options, rem(index, length(options)))

  defp sample_value(%{name: name}, index) do
    cond do
      name =~ "email" -> Enum.at(~w(ana@example.com leo@example.com), index)
      name =~ ~r/name|owner|customer|person/ -> Enum.at(["Ana Lima", "Leo Costa"], index)
      true -> "#{column_label(name)} #{index + 1}"
    end
  end
end
