defmodule BlackboexWeb.Components.Tables.FilterRows do
  @moduledoc """
  Conditions on the columns of a table, one in each line: column, operator and value. Put it in a
  `<form phx-change>`. The form sends `filters`, a map of the position to `column`, `operator` and
  `value`, that `from_params/1` turns into a list.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Shared.ValueField
  import BlackboexWeb.Components.Tables.TableFormat
  import BlackboexWeb.Components.UI.InlineInput
  import BlackboexWeb.Components.UI.InlineSelect

  @without_value ~w(empty not_empty)

  attr :columns, :list, required: true
  attr :filters, :list, required: true
  attr :on_remove, :string, required: true, doc: "event with the `index` of the line"
  attr :templates, :boolean, default: false, doc: "the values are texts such as `{{input.email}}`"
  attr :stacked, :boolean, default: false, doc: "for a narrow panel"

  @spec filter_rows(map()) :: Phoenix.LiveView.Rendered.t()
  def filter_rows(assigns) do
    ~H"""
    <div class="space-y-2" data-role="filters">
      <div
        :for={{filter, index} <- Enum.with_index(@filters)}
        :key={index}
        class={[
          "gap-2",
          if(@stacked,
            do: "relative grid grid-cols-2 rounded-lg border bg-muted/20 p-2 pr-9",
            else: "flex items-center"
          )
        ]}
      >
        <% column = column(@columns, filter["column"]) %>
        <.inline_select
          name={"filters[#{index}][column]"}
          value={column.name}
          options={column_options(@columns, column)}
          aria-label="Column"
          class={["py-1.5", !@stacked && "w-44"]}
        />
        <.inline_select
          name={"filters[#{index}][operator]"}
          value={filter["operator"]}
          options={operator_options(column.type)}
          aria-label="Condition"
          class={["py-1.5", !@stacked && "w-36"]}
        />
        <div :if={needs_value?(filter)} class={if @stacked, do: "col-span-2", else: "w-56"}>
          <.inline_input
            :if={@templates}
            name={"filters[#{index}][value]"}
            value={filter["value"]}
            placeholder="{{input.email}}"
            aria-label="Value"
            phx-debounce="400"
            class="py-1.5 font-mono text-xs"
          />
          <.value_input
            :if={!@templates}
            type={if column.type in ~w(long_text json), do: "text", else: column.type}
            name={"filters[#{index}][value]"}
            value={filter["value"]}
            options={column.options}
            aria-label="Value"
            phx-debounce="300"
            class="py-1.5"
          />
        </div>
        <.button
          type="button"
          variant="ghost-muted"
          size="icon-sm"
          phx-click={@on_remove}
          phx-value-index={index}
          title="Remove the condition"
          aria-label="Remove the condition"
          class={@stacked && "absolute right-1.5 top-2.5"}
        >
          <.icon name="hero-x-mark" class="size-4" />
        </.button>
      </div>
    </div>
    """
  end

  @doc "A condition to start from, on the first column that is still free."
  @spec new_filter([map()], [map()]) :: map()
  def new_filter(columns, filters) do
    used = Enum.map(filters, & &1["column"])
    column = Enum.find(columns, hd(columns), &(&1.name not in used))
    default(column)
  end

  @doc "The conditions of the form. Another column starts its condition again."
  @spec from_params(map(), [map()], [map()]) :: [map()]
  def from_params(params, columns, before) do
    params
    |> Enum.sort_by(fn {index, _filter} -> String.to_integer(index) end)
    |> Enum.with_index(fn {_index, filter}, index ->
      column = column(columns, filter["column"])
      operators = Enum.map(operator_options(column.type), &elem(&1, 1))
      same? = column.name == Enum.at(before, index)["column"]

      if same? and filter["operator"] in operators,
        do: Map.take(filter, ~w(column operator value)),
        else: default(column)
    end)
  end

  @doc "False while a condition still waits for its value."
  @spec complete?(map()) :: boolean()
  def complete?(filter), do: not needs_value?(filter) or filter["value"] not in [nil, ""]

  defp default(column) do
    [{_label, operator} | _more] = operator_options(column.type)
    %{"column" => column.name, "operator" => operator, "value" => ""}
  end

  defp needs_value?(filter), do: filter["operator"] not in @without_value

  # A column that left the table stays in the condition until somebody changes it
  defp column(columns, name),
    do: Enum.find(columns, &(&1.name == name)) || %{name: name, type: "text", options: []}

  defp column_options(columns, column) do
    gone =
      if column in columns, do: [], else: [{"#{column.name} (no longer exists)", column.name}]

    gone ++ Enum.map(columns, &{column_label(&1.name), &1.name})
  end
end
