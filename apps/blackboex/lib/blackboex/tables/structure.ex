defmodule Blackboex.Tables.Structure do
  @moduledoc """
  Changes the columns of a table together with its rows.

  A new name keeps the values, a new type converts them, and a column that leaves takes its values
  with it. When some row does not fit, nothing changes and the error says how many do not.
  """

  alias Blackboex.Files
  alias Blackboex.Repo
  alias Blackboex.Tables.Column
  alias Blackboex.Tables.DataTable
  alias Blackboex.Tables.Rows
  alias Blackboex.Tables.TableQueries

  import Ecto.Query, only: [lock: 2]

  @spec update(DataTable.t(), map()) :: {:ok, DataTable.t()} | {:error, Ecto.Changeset.t()}
  def update(%DataTable{} = table, attrs) do
    # The rows can be many, and they change together or not at all
    Repo.transact(
      fn ->
        table = DataTable |> TableQueries.by_id(table.id) |> lock("FOR UPDATE") |> Repo.one!()
        changeset = DataTable.changeset(table, attrs)

        with {:ok, updated} <- Repo.update(changeset),
             :ok <- convert(changeset, table.columns, updated),
             do: {:ok, updated}
      end,
      timeout: :timer.minutes(2)
    )
  end

  defp convert(changeset, before, updated) do
    if changed?(before, updated.columns),
      do: convert_rows(changeset, before, updated),
      else: :ok
  end

  # Without this, saving only the name of the table would read every row
  defp changed?(before, now) do
    rules = fn columns ->
      Map.new(columns, &{&1.id, {&1.name, &1.type, &1.required, &1.unique, &1.options}})
    end

    old = rules.(before)
    new = rules.(now)
    removed? = Enum.any?(old, fn {id, _rules} -> not is_map_key(new, id) end)

    removed? or
      Enum.any?(new, fn {id, {_name, _type, required, _unique, _options} = rule} ->
        if is_map_key(old, id), do: old[id] != rule, else: required
      end)
  end

  defp convert_rows(changeset, before, updated) do
    names = Map.new(before, &{&1.id, &1.name})
    with_files? = Rows.with_files?(%{updated | columns: before})

    problems =
      updated.id
      |> TableQueries.rows()
      |> Repo.stream(max_rows: 500)
      |> Enum.reduce(%{}, fn row, problems ->
        {data, wrong} = convert_row(row.data, names, updated.columns)
        if data != row.data, do: save(row, data, with_files?, updated.project_id)
        Enum.reduce(wrong, problems, &Map.update(&2, &1, 1, fn count -> count + 1 end))
      end)
      |> Map.merge(repeated(updated), fn _problem, count, _same -> count end)

    if problems == %{}, do: :ok, else: {:error, add_problems(changeset, problems)}
  end

  # A column of files that leaves lets its files go
  defp save(row, data, with_files?, project_id) do
    row = row |> Ecto.Changeset.change(data: data) |> Repo.update!()
    if with_files?, do: Files.use_in_row(project_id, row)
  end

  defp convert_row(data, names, columns) do
    Enum.reduce(columns, {%{}, []}, fn column, {values, wrong} ->
      case Column.cast_value(column, data[names[column.id]]) do
        {:ok, nil} when column.required -> {values, [{column.name, :empty} | wrong]}
        {:ok, nil} -> {values, wrong}
        {:ok, value} -> {Map.put(values, column.name, value), wrong}
        {:error, _message} -> {values, [{column.name, :type} | wrong]}
      end
    end)
  end

  defp repeated(table) do
    for %{unique: true, name: name} <- table.columns,
        %{count: count} = Repo.one(TableQueries.repeated(table.id, name)),
        count > 0,
        into: %{},
        do: {{name, :repeated}, count}
  end

  defp add_problems(changeset, problems) do
    changeset = %{changeset | action: :update}

    Enum.reduce(problems, changeset, fn {{name, problem}, count}, changeset ->
      Ecto.Changeset.add_error(changeset, :columns, "#{name}: #{rows(count)} #{text(problem)}")
    end)
  end

  defp rows(1), do: "1 row"
  defp rows(count), do: "#{count} rows"

  defp text(:empty), do: "without a value"
  defp text(:type), do: "with a value that does not fit"
  defp text(:repeated), do: "with a repeated value"
end
