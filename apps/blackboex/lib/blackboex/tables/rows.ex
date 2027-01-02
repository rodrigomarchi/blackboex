defmodule Blackboex.Tables.Rows do
  @moduledoc """
  Reads and writes the rows of a table. Every value passes through its column, whoever writes it.

  A write locks the table: with a share lock, so nobody changes the columns at the same time, or
  alone when a column does not accept repeated values.
  """

  import Ecto.Query, only: [limit: 2, lock: 2, offset: 2]

  alias Blackboex.Files
  alias Blackboex.FlowExecutions.Json
  alias Blackboex.Repo
  alias Blackboex.Tables.Column
  alias Blackboex.Tables.DataTable
  alias Blackboex.Tables.Row
  alias Blackboex.Tables.TableQueries

  @operators ~w(eq neq contains gt gte lt lte empty not_empty)
  @without_value ~w(empty not_empty)
  @times ~w(inserted_at updated_at)
  @max_limit 1_000
  @max_bytes 262_144

  @typedoc "What is wrong with each column, or with the whole request (`\"base\"`)."
  @type errors :: %{String.t() => String.t()}
  @type options :: [
          filters: [map()],
          search: String.t() | nil,
          sort: {:asc | :desc, String.t()} | nil,
          limit: pos_integer(),
          offset: non_neg_integer()
        ]

  @spec operators() :: [String.t()]
  def operators, do: @operators

  @doc """
  Finds rows, the newest first. A filter is `%{"column" => _, "operator" => _, "value" => _}`, and
  a row must match all of them.
  """
  @spec list(DataTable.t(), options()) :: {:ok, [Row.t()]} | {:error, errors()}
  def list(table, opts \\ []) do
    with {:ok, query} <- select(table, opts) do
      {:ok,
       query
       |> limit(^min(opts[:limit] || 100, @max_limit))
       |> offset(^(opts[:offset] || 0))
       |> Repo.all()}
    end
  end

  @doc "The query of `list/2`, without a limit."
  @spec select(DataTable.t(), options()) :: {:ok, Ecto.Query.t()} | {:error, errors()}
  def select(table, opts) do
    with {:ok, query} <- query(table, opts),
         {:ok, sort} <- check_sort(table, opts[:sort] || {:desc, "inserted_at"}),
         do: {:ok, TableQueries.sort(query, sort)}
  end

  @spec count(DataTable.t(), options()) :: {:ok, non_neg_integer()} | {:error, errors()}
  def count(table, opts \\ []) do
    with {:ok, query} <- query(table, opts), do: {:ok, Repo.aggregate(query, :count)}
  end

  @spec get(DataTable.t(), String.t()) :: Row.t() | nil
  def get(table, id) do
    case Ecto.UUID.cast(id) do
      {:ok, id} -> table.id |> TableQueries.rows() |> TableQueries.by_id(id) |> Repo.one()
      :error -> nil
    end
  end

  @doc "Adds a row. With an `:id` that already exists it returns that row, so it can be repeated."
  @spec insert(DataTable.t(), map(), id: Ecto.UUID.t()) :: {:ok, Row.t()} | {:error, errors()}
  def insert(table, data, opts \\ []) do
    write(table, fn table ->
      case opts[:id] && get(table, opts[:id]) do
        %Row{} = row -> {:ok, row}
        nil -> save(table, %Row{table_id: table.id, id: opts[:id] || Ecto.UUID.generate()}, data)
      end
    end)
  end

  @doc "Adds many rows, or none when one of them is wrong. The error says which, from 1."
  @spec insert_all(DataTable.t(), [map()]) ::
          {:ok, non_neg_integer()} | {:error, {pos_integer(), errors()}}
  def insert_all(table, list) do
    write(table, fn table ->
      list
      |> Enum.with_index(1)
      |> Enum.reduce_while({:ok, 0}, fn {data, index}, _done -> save_next(table, data, index) end)
    end)
  end

  @doc "Changes some values of a row. An empty value clears the column."
  @spec update(DataTable.t(), Ecto.UUID.t(), map()) ::
          {:ok, Row.t()} | {:error, :not_found | errors()}
  def update(table, id, changes) do
    write(table, fn table ->
      case get(table, id) do
        nil -> {:error, :not_found}
        row -> save(table, row, Map.merge(row.data, changes))
      end
    end)
  end

  @spec delete(DataTable.t(), Ecto.UUID.t()) :: {:ok, Row.t()} | {:error, :not_found}
  def delete(table, id) do
    with %Row{} = row <- get(table, id), {:ok, row} <- Repo.delete(row, stale_error_field: :id) do
      {:ok, row}
    else
      _gone -> {:error, :not_found}
    end
  end

  @doc "Runs a function that writes, with the columns as they are now."
  @spec write(DataTable.t(), (DataTable.t() -> {:ok, result} | {:error, error})) ::
          {:ok, result} | {:error, error | errors()}
        when result: term(), error: term()
  def write(table, fun) do
    lock = if Enum.any?(table.columns, & &1.unique), do: :alone, else: :shared

    Repo.transact(fn ->
      case table.id |> then(&TableQueries.by_id(DataTable, &1)) |> locked(lock) |> Repo.one() do
        nil -> {:error, %{"base" => "the table no longer exists"}}
        table -> fun.(table)
      end
    end)
  end

  @doc "The values as the columns keep them, or what is wrong with them."
  @spec cast(DataTable.t(), map()) :: {:ok, map()} | {:error, errors()}
  def cast(table, data) do
    unknown = data |> Map.keys() |> Enum.reject(&column(table, &1))
    errors = Map.new(unknown, &{&1, "is not a column of this table"})

    {data, errors} =
      Enum.reduce(table.columns, {%{}, errors}, fn column, {values, errors} ->
        case Column.cast_value(column, data[column.name]) do
          {:ok, nil} when column.required ->
            {values, Map.put(errors, column.name, "is required")}

          {:ok, nil} ->
            {values, errors}

          {:ok, value} ->
            {Map.put(values, column.name, value), errors}

          {:error, message} ->
            {values, Map.put(errors, column.name, message)}
        end
      end)

    if errors == %{}, do: normalize(data), else: {:error, errors}
  end

  # ── Private ──────────────────────────────────────────────────

  defp locked(query, :alone), do: lock(query, "FOR UPDATE")
  defp locked(query, :shared), do: lock(query, "FOR SHARE")

  defp save(table, row, data) do
    with {:ok, data} <- cast(table, data),
         data = Files.resolve(table.project_id, data),
         :ok <- check_files(table, row, data),
         :ok <- check_unique(table, row, data),
         {:ok, row} <- row |> Ecto.Changeset.change(data: data) |> Repo.insert_or_update() do
      if with_files?(table), do: Files.use_in_row(table.project_id, row)
      {:ok, row}
    end
  end

  @doc "Whether a row of the table can have files."
  @spec with_files?(DataTable.t()) :: boolean()
  def with_files?(table), do: Enum.any?(table.columns, &(&1.type in ~w(file json)))

  # Data of another system can also have a `file_id`, but not in a column of files. A file that the
  # row already had can be deleted since, and the rest of the row still changes
  defp check_files(table, row, data) do
    missing =
      for %{type: "file", name: name} <- table.columns,
          data[name] != (row.data || %{})[name],
          Files.missing(table.project_id, data[name]) != [],
          into: %{},
          do: {name, "is not a file of this project"}

    if missing == %{}, do: :ok, else: {:error, missing}
  end

  defp save_next(table, data, index) do
    case save(table, %Row{table_id: table.id, id: Ecto.UUID.generate()}, data) do
      {:ok, _row} -> {:cont, {:ok, index}}
      {:error, errors} -> {:halt, {:error, {index, errors}}}
    end
  end

  defp normalize(data) do
    with {:ok, data} <- Json.normalize(data) do
      if byte_size(Jason.encode!(data)) > @max_bytes,
        do: {:error, %{"base" => "the row is larger than 256 KB"}},
        else: {:ok, data}
    else
      {:error, message} -> {:error, %{"base" => message}}
    end
  end

  defp check_unique(table, row, data) do
    repeated =
      for %{unique: true, name: name} <- table.columns,
          value = data[name],
          table.id |> TableQueries.duplicates(name, value, row.id) |> Repo.exists?(),
          into: %{},
          do: {name, "is already in another row"}

    if repeated == %{}, do: :ok, else: {:error, repeated}
  end

  defp query(table, opts) do
    with {:ok, filters} <- check_filters(table, opts[:filters] || []) do
      {:ok,
       table.id
       |> TableQueries.rows()
       |> TableQueries.filter(filters)
       |> TableQueries.search(opts[:search])}
    end
  end

  defp check_filters(table, filters) do
    Enum.reduce_while(filters, {:ok, []}, fn filter, {:ok, checked} ->
      case check_filter(table, filter) do
        {:ok, filter} -> {:cont, {:ok, [filter | checked]}}
        {:error, message} -> {:halt, {:error, %{"base" => message}}}
      end
    end)
  end

  defp check_filter(_table, %{"column" => "id"} = filter),
    do: {:ok, {"id", "eq", filter["value"]}}

  defp check_filter(table, %{"column" => name} = filter) do
    operator = filter["operator"] || "eq"
    column = column(table, name)

    cond do
      column == nil -> {:error, "there is no column #{inspect(name)}"}
      operator not in @operators -> {:error, "there is no operator #{inspect(operator)}"}
      operator in @without_value -> {:ok, {name, operator, nil}}
      operator == "contains" -> {:ok, {name, operator, to_text(filter["value"])}}
      true -> check_value(column, operator, filter["value"])
    end
  end

  defp check_filter(_table, _filter), do: {:error, "a condition needs a column"}

  # A choice that no longer exists matches nothing, and is not a mistake
  defp check_value(%{type: "choice", name: name}, operator, value) when value not in [nil, ""],
    do: {:ok, {name, operator, value}}

  defp check_value(column, operator, value) do
    case {Column.cast_value(column, value), operator} do
      {{:ok, nil}, "eq"} -> {:ok, {column.name, "empty", nil}}
      {{:ok, nil}, "neq"} -> {:ok, {column.name, "not_empty", nil}}
      {{:ok, nil}, _operator} -> {:error, "the condition of #{column.name} needs a value"}
      {{:ok, value}, _operator} -> {:ok, {column.name, operator, value}}
      {{:error, message}, _operator} -> {:error, "#{column.name} #{message}"}
    end
  end

  defp check_sort(table, {_direction, name} = sort) do
    if name in @times or column(table, name),
      do: {:ok, sort},
      else: {:error, %{"base" => "there is no column #{inspect(name)}"}}
  end

  defp column(table, name), do: Enum.find(table.columns, &(&1.name == name))

  defp to_text(value) when is_binary(value) or is_number(value) or is_boolean(value),
    do: to_string(value)

  defp to_text(value), do: Jason.encode!(value)
end
