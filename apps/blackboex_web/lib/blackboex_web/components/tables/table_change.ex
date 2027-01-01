defmodule BlackboexWeb.Components.Tables.TableChange do
  @moduledoc """
  A change that the AI wants to make in a table, in words: which rows, and each value, with the
  one that the row has now. The model wrote it, so it can have any shape.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Tables.TableFormat

  alias Blackboex.Tables

  attr :table, :map, required: true

  attr :change, :map,
    required: true,
    doc: "`action`, `filters` and `values`, as the tool gets them"

  @spec table_change(map()) :: Phoenix.LiveView.Rendered.t()
  def table_change(%{table: table, change: change} = assigns) do
    filters = if objects?(change["filters"]), do: change["filters"], else: []
    {count, row} = rows(table, change["action"], change["filters"])
    values = if is_map(change["values"]), do: change["values"], else: %{}

    assigns =
      assign(assigns,
        title: title(change["action"], count),
        conditions: Enum.map(filters, &condition(table, &1)),
        values: for({name, value} <- Enum.sort(values), do: {column(table, name), value}),
        row: row
      )

    ~H"""
    <div
      class="divide-y divide-border/60 rounded-lg border bg-muted/20 text-sm"
      data-role="table-change"
    >
      <p class="flex flex-wrap gap-x-1.5 px-3 py-2">
        <span class="font-medium">{@title}</span>
        <span
          :for={{{name, operator, value}, index} <- Enum.with_index(@conditions)}
          class="contents"
        >
          <span class="text-muted-foreground">{if index == 0, do: "where", else: "and"}</span>
          <span>{name}</span>
          <span class="text-muted-foreground">{operator}</span>
          <span class="font-medium">{value}</span>
        </span>
      </p>
      <dl :if={@values != []} class="divide-y divide-border/60">
        <div
          :for={{column, value} <- @values}
          class="grid gap-x-4 gap-y-0.5 px-3 py-2 sm:grid-cols-[10rem_1fr]"
        >
          <dt class="flex min-w-0 items-center gap-1.5 text-muted-foreground">
            <.type_icon type={column.type} />
            <span class="truncate">{column_label(column.name)}</span>
          </dt>
          <dd class="flex min-w-0 flex-wrap items-center gap-2 break-words">
            <span :if={@row} class="opacity-60" title="Now">
              <.cell column={column} value={@row.data[column.name]} />
            </span>
            <.icon :if={@row} name="hero-arrow-right-micro" class="size-3 text-muted-foreground" />
            <.new_value column={column} value={value} />
          </dd>
        </div>
      </dl>
    </div>
    """
  end

  attr :column, :map, required: true
  attr :value, :any, required: true

  defp new_value(assigns) do
    case Tables.cast_value(assigns.column, assigns.value) do
      {:ok, value} ->
        assigns = assign(assigns, :value, value)
        ~H"<.cell column={@column} value={@value} />"

      # The table will refuse it, and the AI will read why
      {:error, _message} ->
        ~H|<span class="text-destructive-foreground">{written(@value)}</span>|
    end
  end

  # How many rows match now, and the row when it is only one
  defp rows(_table, "insert", _filters), do: {1, nil}

  defp rows(table, _action, filters) do
    with true <- objects?(filters),
         {:ok, count} <- Tables.count_rows(table, filters: filters),
         {:ok, rows} <- Tables.list_rows(table, filters: filters, limit: 1) do
      {count, if(count == 1, do: List.first(rows))}
    else
      _wrong_filters -> {nil, nil}
    end
  end

  defp title("insert", _count), do: "Add 1 row"
  defp title("update", count), do: "Change #{how_many(count)}"
  defp title("delete", count), do: "Delete #{how_many(count)}"

  defp how_many(nil), do: "rows"
  defp how_many(1), do: "1 row"
  defp how_many(count), do: "#{count} rows"

  defp condition(table, %{"column" => name} = filter) do
    column = column(table, name)
    operator = filter["operator"] || "eq"

    words =
      Enum.find_value(operator_options(column.type), operator, fn {words, value} ->
        value == operator && words
      end)

    value = if operator in ~w(empty not_empty), do: "", else: written(filter["value"])
    {column_label(column.name), words, value}
  end

  defp condition(_table, filter), do: {written(filter), "", ""}

  defp column(table, name) do
    Enum.find(
      table.columns,
      %{name: written(name), type: "text", options: []},
      &(&1.name == name)
    )
  end

  defp objects?(list), do: is_list(list) and list != [] and Enum.all?(list, &is_map/1)

  defp written(text) when is_binary(text), do: text
  defp written(other), do: Jason.encode!(other)
end
