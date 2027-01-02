defmodule BlackboexWeb.Components.FlowEditor.TableProperties do
  @moduledoc """
  What a table node does: the table, the operation, which rows and which values. Events:
  `update_node_data`, and `table_filters`, `add_table_filter`, `remove_table_filter` and
  `table_values`.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.FlowEditor.StartHint
  import BlackboexWeb.Components.Shared.ChoiceTiles
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.Shared.InlineCode
  import BlackboexWeb.Components.Tables.FilterRows
  import BlackboexWeb.Components.Tables.TableFormat
  import BlackboexWeb.Components.UI.FieldLabel
  import BlackboexWeb.Components.UI.InlineInput
  import BlackboexWeb.Components.UI.InlineSelect

  @operations [
    {"find", "Find", "hero-magnifying-glass"},
    {"insert", "Add", "hero-plus-circle"},
    {"update", "Change", "hero-pencil-square"},
    {"delete", "Delete", "hero-trash"}
  ]

  attr :data, :map, required: true
  attr :node_id, :string, required: true
  attr :tables, :list, required: true
  attr :tables_path, :string, required: true

  @spec table_properties(map()) :: Phoenix.LiveView.Rendered.t()
  def table_properties(%{tables: []} = assigns) do
    ~H"""
    <div class="rounded-lg border border-dashed p-6 text-center">
      <.icon name="hero-table-cells" class="mx-auto size-8 text-accent-teal" />
      <p class="mt-2 text-sm font-medium">This project has no tables yet</p>
      <p class="mt-1 text-muted-caption">Create one, and flows can keep data in it.</p>
      <.button variant="outline" size="sm" class="mt-4" href={"#{@tables_path}/new"} target="_blank">
        <.icon name="hero-plus" class="size-4" /> New table
      </.button>
    </div>
    """
  end

  def table_properties(assigns) do
    table = Enum.find(assigns.tables, &(&1.id == assigns.data["table_id"]))

    assigns =
      assign(assigns,
        table: table,
        operation: assigns.data["operation"] || "find",
        operations: @operations,
        filters: assigns.data["filters"] || []
      )

    ~H"""
    <div class="space-y-5">
      <form id="flow-prop-form-table_id" phx-change="update_node_data">
        <.field_label icon="hero-table-cells" icon_color="text-accent-teal">Table</.field_label>
        <.inline_select
          name="table_id"
          value={@table && @table.id}
          options={
            if(@table, do: [], else: [{"Choose a table", ""}]) ++ Enum.map(@tables, &{&1.name, &1.id})
          }
          data-testid="flow-prop-table_id"
        />
      </form>

      <div :if={@table} class="flex items-center gap-3 rounded-lg border bg-muted/20 p-3">
        <.icon_badge icon="hero-table-cells" color="accent-teal" />
        <div class="min-w-0 flex-1"><.column_chips columns={@table.columns} max={4} /></div>
        <.button
          variant="ghost-muted"
          size="icon-sm"
          href={"#{@tables_path}/#{@table.id}"}
          target="_blank"
          title="Open the table"
          aria-label="Open the table"
        >
          <.icon name="hero-arrow-top-right-on-square" class="size-4" />
        </.button>
      </div>

      <%= if @table do %>
        <.choice_tiles
          options={@operations}
          selected={@operation}
          event="update_node_data"
          field="operation"
          label="What to do"
          cols="2"
        />

        <section :if={@operation != "insert"} class="space-y-2">
          <.field_label icon="hero-funnel" icon_color="text-accent-sky">Which rows</.field_label>
          <form
            :if={@filters != []}
            id={"table-filters-#{@node_id}"}
            phx-change="table_filters"
            phx-submit="table_filters"
          >
            <.filter_rows
              columns={filter_columns(@table)}
              filters={@filters}
              on_remove="remove_table_filter"
              templates
              stacked
            />
          </form>
          <.hint :if={@filters == [] and @operation == "find"}>All of them.</.hint>
          <.hint :if={@filters == [] and @operation != "find"} tone="warning">
            Say which rows with at least one condition.
          </.hint>
          <.button type="button" variant="outline" size="compact" phx-click="add_table_filter">
            <.icon name="hero-plus" class="size-3.5" /> Add condition
          </.button>
        </section>

        <form
          :if={@operation in ~w(insert update)}
          id={"table-values-#{@node_id}"}
          phx-change="table_values"
          phx-submit="table_values"
          class="space-y-3"
          autocomplete="off"
        >
          <.field_label icon="hero-pencil" icon_color="text-accent-amber">Values</.field_label>
          <.template_value
            :for={column <- @table.columns}
            column={column}
            value={(@data["values"] || %{})[column.name]}
            required={column.required and @operation == "insert"}
          />
          <.hint :if={@operation == "update"}>An empty field keeps what the row has.</.hint>
        </form>

        <.hint icon="hero-arrow-down-on-square-mini">
          Values can be a text, or data of the flow, such as
          <.inline_code>{"{{input.email}}"}</.inline_code>
          or <.inline_code>{"{{state.total}}"}</.inline_code>.
        </.hint>
        <.start_hint />

        <.choice_tiles
          :if={@operation == "find"}
          options={[
            {"list", "Every row", "hero-queue-list"},
            {"first", "Only the first", "hero-document"}
          ]}
          selected={@data["result"] || "list"}
          event="update_node_data"
          field="result"
          label="What the next step receives"
          cols="2"
        />
        <.hint>{output(@operation, @data["result"])}</.hint>
      <% end %>
    </div>
    """
  end

  attr :column, :map, required: true
  attr :value, :any, required: true
  attr :required, :boolean, required: true

  defp template_value(assigns) do
    assigns = assign(assigns, :known, known_values(assigns.column))

    ~H"""
    <label class="block">
      <span class="mb-1 flex items-center gap-1.5 text-xs">
        <.type_icon type={@column.type} />
        {column_label(@column.name)}
        <span :if={@required} class="text-destructive" title="Required">*</span>
      </span>
      <.inline_input
        name={"values[#{@column.name}]"}
        value={text(@value)}
        placeholder={"{{input.#{@column.name}}}"}
        list={@known != [] && "values-of-#{@column.name}"}
        phx-debounce="400"
        class="py-1.5 font-mono text-xs"
        data-testid={"flow-table-value-#{@column.name}"}
      />
      <datalist :if={@known != []} id={"values-of-#{@column.name}"}>
        <option :for={value <- @known} value={value} />
      </datalist>
    </label>
    """
  end

  @doc "The columns of a condition of a flow. A row that another step found is chosen by its id."
  @spec filter_columns(map()) :: [map()]
  def filter_columns(table), do: table.columns ++ [%{name: "id", type: "id", options: []}]

  defp known_values(%{type: "choice", options: options}), do: options
  defp known_values(%{type: "boolean"}), do: ~w(true false)
  defp known_values(_column), do: []

  # An agent can write a value that is not a text
  defp text(value) when is_binary(value) or is_nil(value), do: value
  defp text(value), do: Jason.encode!(value)

  defp output("find", "first"),
    do: "The next step receives the row, or nothing when none matches."

  defp output("find", _list), do: "The next step receives a list of rows."
  defp output("insert", _result), do: "The next step receives the new row, with its id."

  defp output(_change, _result),
    do: "The next step receives how many rows, in count, and the rows, in rows."
end
