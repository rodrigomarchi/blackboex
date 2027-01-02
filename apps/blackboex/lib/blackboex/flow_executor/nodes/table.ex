defmodule Blackboex.FlowExecutor.Nodes.Table do
  @moduledoc """
  Reads or changes the rows of a table of the project.

  - `find`: the rows that match, or the first one with `result: "first"`
  - `insert`: adds a row with `values`
  - `update`: changes the rows that match. With `insert_missing`, adds one when none does
  - `delete`: removes the rows that match

  Values and filters are texts with `{{input.x}}` and `{{state.x}}`. The output is also in the
  state. A node that a deploy interrupted runs again without adding a second row.
  """

  @behaviour Blackboex.FlowExecutor.Node

  alias Blackboex.FlowExecutor.Node
  alias Blackboex.FlowExecutor.Template
  alias Blackboex.Repo
  alias Blackboex.Tables

  # Rows that one node can change
  @max_changes 1_000

  @impl true
  @spec run(Node.arguments(), Node.context(), keyword()) :: {:ok, map()} | {:error, String.t()}
  def run(arguments, context, options) do
    with {:ok, table} <- load(context, options[:table_id]),
         {:ok, filters} <- filters(options[:filters], arguments),
         values =
           Map.new(options[:values], fn {name, v} -> {name, Template.value(v, arguments)} end),
         {:ok, output} <- operate(options[:operation], table, filters, values, context, options) do
      {:ok, %{output: output, state: Map.put(arguments.state, options[:state_key], output)}}
    end
  end

  @impl true
  @spec undo(term(), Node.arguments(), Node.context(), keyword()) :: :ok | {:error, term()}
  def undo(%{"id" => id}, _arguments, context, options) do
    if options[:undo], do: delete(context, options[:table_id], id), else: :ok
  end

  def undo(_output, _arguments, _context, _options), do: :ok

  # A row that somebody deleted meanwhile is undone too
  defp delete(context, table_id, id) do
    with {:ok, table} <- load(context, table_id),
         {:error, :not_found} <- Tables.delete_row(table, id) do
      :ok
    else
      {:ok, _row} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  # ── Operations ───────────────────────────────────────────────

  defp operate("find", table, filters, _values, _context, options) do
    first? = options[:result] == "first"
    limit = if first?, do: 1, else: options[:limit]
    sort = if options[:sort], do: {direction(options[:sort_direction]), options[:sort]}

    with {:ok, rows} <-
           result(Tables.list_rows(table, filters: filters, sort: sort, limit: limit)) do
      rows = Enum.map(rows, &Tables.row_map/1)
      {:ok, if(first?, do: List.first(rows), else: rows)}
    end
  end

  defp operate("insert", table, _filters, values, context, _options),
    do: insert(table, values, context)

  defp operate(_change, _table, [], _values, _context, _options),
    do: {:error, "say which rows to change, with at least one condition"}

  defp operate("update", table, filters, values, context, options) do
    change(table, filters, fn
      [] -> insert_missing(options[:insert_missing], table, values, context)
      rows -> each(rows, &Tables.update_row(table, &1.id, values))
    end)
  end

  defp operate("delete", table, filters, _values, _context, _options),
    do: change(table, filters, fn rows -> each(rows, &Tables.delete_row(table, &1.id)) end)

  defp insert(table, values, context) do
    with {:ok, row} <- result(Tables.insert_row(table, values, id: row_id(context))),
         do: {:ok, Tables.row_map(row)}
  end

  defp insert_missing(true, table, values, context),
    do: with({:ok, row} <- insert(table, values, context), do: {:ok, [row]})

  defp insert_missing(_no, _table, _values, _context), do: {:ok, []}

  # All the rows change, or none
  defp change(table, filters, fun) do
    Repo.transact(fn ->
      with {:ok, rows} <-
             result(Tables.list_rows(table, filters: filters, limit: @max_changes)),
           {:ok, rows} <- fun.(rows),
           do: {:ok, %{"count" => length(rows), "rows" => rows}}
    end)
  end

  defp each(rows, fun) do
    Enum.reduce_while(rows, {:ok, []}, fn row, {:ok, done} ->
      case fun.(row) do
        {:ok, row} -> {:cont, {:ok, done ++ [Tables.row_map(row)]}}
        # Somebody deleted it meanwhile
        {:error, :not_found} -> {:cont, {:ok, done}}
        error -> {:halt, result(error)}
      end
    end)
  end

  # The same node of the same execution always adds the same row
  defp row_id(context) do
    <<id::binary-size(16), _rest::binary>> =
      :crypto.hash(:sha256, "table:#{context.node_execution_id}")

    Ecto.UUID.load!(id)
  end

  # ── Private ──────────────────────────────────────────────────

  defp load(context, id) do
    case Tables.get(context.project_id, id) do
      nil -> {:error, "the table of this node does not exist in the project"}
      table -> {:ok, table}
    end
  end

  # An empty value would match every row without a value
  defp filters(filters, arguments) do
    filters =
      for filter <- filters, do: Map.update(filter, "value", nil, &Template.value(&1, arguments))

    blank =
      Enum.find(filters, fn filter ->
        filter["operator"] not in ["empty", "not_empty"] and filter["value"] in [nil, ""]
      end)

    if blank,
      do: {:error, "the condition of #{blank["column"]} has no value"},
      else: {:ok, filters}
  end

  defp direction("desc"), do: :desc
  defp direction(_direction), do: :asc

  defp result({:ok, result}), do: {:ok, result}

  defp result({:error, errors}) do
    {:error,
     Enum.map_join(errors, "; ", fn
       {"base", message} -> message
       {name, message} -> "#{name} #{message}"
     end)}
  end
end
