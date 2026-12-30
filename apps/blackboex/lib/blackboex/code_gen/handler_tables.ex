defmodule Blackboex.CodeGen.HandlerTables do
  @moduledoc """
  The tables of the project, for the code of an API. A table is named by its slug.

      table_find("customers", %{"plan" => "paid"}, sort: "name", limit: 20)
      table_get("customers", id)
      table_insert("customers", %{"name" => "Ana"})
      table_update("customers", id, %{"plan" => "paid"})
      table_delete("customers", id)

  `Sandbox` puts the project in the process that runs the handler. The tests of an API have no
  project: there, tables are empty, accept any column and live only in the test.
  """

  alias Blackboex.FlowExecutions.Json
  alias Blackboex.Tables

  @project_key {__MODULE__, :project_id}
  @memory_key {__MODULE__, :memory}

  @functions [table_find: 1, table_find: 2, table_find: 3, table_get: 2, table_insert: 2] ++
               [table_update: 3, table_delete: 2]

  @type row :: map()
  @type errors :: %{String.t() => String.t()}

  @doc "What the code of an API imports."
  @spec functions() :: keyword(arity())
  def functions, do: @functions

  @doc "Says which tables the current process can use. `nil` is a test, with empty tables."
  @spec put_project(Ecto.UUID.t() | nil) :: :ok
  def put_project(project_id) do
    Process.put(@project_key, project_id)
    Process.put(@memory_key, %{})
    :ok
  end

  @doc """
  Rows where each column has the value, the newest first. Options: `:sort` (a column), `:desc`
  (`true` to invert), `:limit` (100, at most 1000) and `:offset`.
  """
  @spec table_find(String.t(), map(), keyword()) :: [row()]
  def table_find(slug, values \\ %{}, opts \\ []) do
    values = text_keys(values)
    direction = if opts[:desc], do: :desc, else: :asc

    options = [
      sort: opts[:sort] && {direction, to_string(opts[:sort])},
      limit: opts[:limit] || 100,
      offset: opts[:offset] || 0
    ]

    with_table(slug, &find(&1, values, options), &find_in_memory(&1, values, options))
  end

  defp find(table, values, options) do
    filters = for {name, value} <- values, do: %{"column" => name, "value" => value}

    case Tables.list_rows(table, [filters: filters] ++ options) do
      {:ok, rows} ->
        Enum.map(rows, &Tables.row_map/1)

      {:error, %{"base" => message}} ->
        raise ArgumentError, "table #{table.slug}: #{message}"
    end
  end

  defp find_in_memory(rows, values, options) do
    rows
    |> Enum.filter(&(Map.take(&1, Map.keys(values)) == values))
    |> sort(options[:sort])
    |> Enum.slice(options[:offset], options[:limit])
  end

  defp sort(rows, nil), do: rows
  defp sort(rows, {direction, column}), do: Enum.sort_by(rows, & &1[column], direction)

  @spec table_get(String.t(), String.t()) :: row() | nil
  def table_get(slug, id) do
    with_table(
      slug,
      fn table ->
        row = Tables.get_row(table, id)
        row && Tables.row_map(row)
      end,
      fn rows -> Enum.find(rows, &(&1["id"] == id)) end
    )
  end

  @spec table_insert(String.t(), map()) :: {:ok, row()} | {:error, errors()}
  def table_insert(slug, values) do
    values = text_keys(values)

    with_table(slug, &(&1 |> Tables.insert_row(values) |> result()), fn rows ->
      row = Map.put(values, "id", Ecto.UUID.generate())
      remember(slug, [row | rows])
      {:ok, row}
    end)
  end

  @spec table_update(String.t(), String.t(), map()) ::
          {:ok, row()} | {:error, :not_found | errors()}
  def table_update(slug, id, values) do
    values = text_keys(values)

    with_table(slug, &(&1 |> Tables.update_row(id, values) |> result()), fn rows ->
      change_memory(slug, rows, id, &[Map.merge(&1, values)])
    end)
  end

  @spec table_delete(String.t(), String.t()) :: {:ok, row()} | {:error, :not_found}
  def table_delete(slug, id) do
    with_table(slug, &(&1 |> Tables.delete_row(id) |> result()), fn rows ->
      change_memory(slug, rows, id, fn _row -> [] end)
    end)
  end

  # ── Private ──────────────────────────────────────────────────

  defp with_table(slug, in_project, in_memory) do
    case Process.get(@project_key) do
      nil ->
        in_memory.(Map.get(Process.get(@memory_key, %{}), slug, []))

      project_id ->
        case Tables.get_by_slug(project_id, slug) do
          nil -> raise ArgumentError, "this project has no table #{inspect(slug)}"
          table -> in_project.(table)
        end
    end
  end

  defp change_memory(slug, rows, id, fun) do
    case Enum.find(rows, &(&1["id"] == id)) do
      nil ->
        {:error, :not_found}

      row ->
        changed = fun.(row)
        remember(slug, Enum.flat_map(rows, &if(&1["id"] == id, do: changed, else: [&1])))
        {:ok, List.first(changed) || row}
    end
  end

  defp remember(slug, rows),
    do: Process.put(@memory_key, Map.put(Process.get(@memory_key, %{}), slug, rows))

  defp result({:ok, row}), do: {:ok, Tables.row_map(row)}
  defp result(error), do: error

  # The code can use atoms as keys, and structs of dates as values
  defp text_keys(values) do
    case Json.normalize(values) do
      {:ok, %{} = values} -> values
      _error -> raise ArgumentError, "the values of a row must be a map that can become JSON"
    end
  end
end
