defmodule Blackboex.Tables do
  @moduledoc """
  The Tables context: data of a project that people, flows, agents and APIs share.

  The columns are data of Blackboex, and the rows are JSON. So a table changes at once, without a
  migration, and `Blackboex.Tables.Rows` is the only place that writes a row.
  """

  alias Blackboex.Audit
  alias Blackboex.Projects.Project
  alias Blackboex.Repo
  alias Blackboex.Tables.Column
  alias Blackboex.Tables.Csv
  alias Blackboex.Tables.DataTable
  alias Blackboex.Tables.Prompt
  alias Blackboex.Tables.Row
  alias Blackboex.Tables.Rows
  alias Blackboex.Tables.Structure
  alias Blackboex.Tables.TableQueries

  @oldest {:asc, "inserted_at"}

  # ── Tables ───────────────────────────────────────────────────

  @spec list(Ecto.UUID.t()) :: [DataTable.t()]
  def list(project_id), do: project_id |> TableQueries.for_project() |> Repo.all()

  @doc "How many rows each table of the project has. An empty table is not in the map."
  @spec row_counts(Ecto.UUID.t()) :: %{Ecto.UUID.t() => pos_integer()}
  def row_counts(project_id),
    do: project_id |> TableQueries.row_counts() |> Repo.all() |> Map.new()

  @doc "The newest rows of each of some tables, for a preview."
  @spec newest_rows([DataTable.t()], pos_integer()) :: %{Ecto.UUID.t() => [Row.t()]}
  def newest_rows(tables, count) do
    tables
    |> Enum.map(& &1.id)
    |> TableQueries.newest_rows(count)
    |> Repo.all()
    |> Enum.group_by(& &1.table_id)
  end

  @spec get(Ecto.UUID.t(), String.t()) :: DataTable.t() | nil
  def get(project_id, id) do
    case Ecto.UUID.cast(id) do
      {:ok, id} ->
        project_id |> TableQueries.for_project() |> TableQueries.by_id(id) |> Repo.one()

      :error ->
        nil
    end
  end

  @spec get_by_slug(Ecto.UUID.t(), String.t()) :: DataTable.t() | nil
  def get_by_slug(project_id, slug),
    do: project_id |> TableQueries.for_project() |> TableQueries.by_slug(slug) |> Repo.one()

  @spec change(DataTable.t(), map()) :: Ecto.Changeset.t()
  defdelegate change(table, attrs \\ %{}), to: DataTable, as: :changeset

  @doc "The slug comes from the name, unless the table is a copy of one that already has it."
  @spec create(Project.t(), map()) :: {:ok, DataTable.t()} | {:error, Ecto.Changeset.t()}
  def create(%Project{} = project, attrs) do
    %DataTable{
      project_id: project.id,
      organization_id: project.organization_id,
      slug: attrs[:slug]
    }
    |> change(attrs)
    |> Repo.insert()
  end

  @doc "Changes the table and converts its rows. See `Blackboex.Tables.Structure`."
  @spec update(DataTable.t(), map()) :: {:ok, DataTable.t()} | {:error, Ecto.Changeset.t()}
  defdelegate update(table, attrs), to: Structure

  @doc "Deletes the table and all its rows."
  @spec delete(DataTable.t()) :: {:ok, DataTable.t()} | {:error, Ecto.Changeset.t()}
  def delete(table), do: table |> Repo.delete() |> Audit.record("table.deleted")

  @doc "The tables with their columns, for the prompt of an agent."
  @spec describe([DataTable.t()]) :: String.t()
  defdelegate describe(tables), to: Prompt

  # ── Rows ─────────────────────────────────────────────────────

  @spec list_rows(DataTable.t(), Rows.options()) :: {:ok, [Row.t()]} | {:error, Rows.errors()}
  defdelegate list_rows(table, opts \\ []), to: Rows, as: :list

  @spec count_rows(DataTable.t(), Rows.options()) ::
          {:ok, non_neg_integer()} | {:error, Rows.errors()}
  defdelegate count_rows(table, opts \\ []), to: Rows, as: :count

  @spec get_row(DataTable.t(), String.t()) :: Row.t() | nil
  defdelegate get_row(table, id), to: Rows, as: :get

  @spec insert_row(DataTable.t(), map(), id: Ecto.UUID.t()) ::
          {:ok, Row.t()} | {:error, Rows.errors()}
  defdelegate insert_row(table, data, opts \\ []), to: Rows, as: :insert

  @spec insert_rows(DataTable.t(), [map()]) ::
          {:ok, non_neg_integer()} | {:error, {pos_integer(), Rows.errors()}}
  defdelegate insert_rows(table, list), to: Rows, as: :insert_all

  @spec update_row(DataTable.t(), Ecto.UUID.t(), map()) ::
          {:ok, Row.t()} | {:error, :not_found | Rows.errors()}
  defdelegate update_row(table, id, changes), to: Rows, as: :update

  @spec delete_row(DataTable.t(), Ecto.UUID.t()) :: {:ok, Row.t()} | {:error, :not_found}
  defdelegate delete_row(table, id), to: Rows, as: :delete

  @doc "Turns a value into what a column of this type keeps. An empty one is `nil`."
  @spec cast_value(%{:type => String.t(), optional(atom()) => term()}, term()) ::
          {:ok, term()} | {:error, String.t()}
  defdelegate cast_value(column, value), to: Column

  @doc "The name of a column from what a person wrote."
  @spec column_name(String.t()) :: String.t()
  defdelegate column_name(text), to: Column, as: :name

  @doc "The row as a flow, an agent or an API sees it."
  @spec row_map(Row.t()) :: map()
  defdelegate row_map(row), to: Row, as: :to_map

  @doc "What people wrote in a row that `row_map/1` made, to show it to them."
  @spec written(term()) :: term()
  defdelegate written(row), to: Row

  # ── Files ────────────────────────────────────────────────────

  @doc "The rows to export, with `:filters`, `:search` and `:sort`. Without an order, from the oldest."
  @spec export_query(DataTable.t(), Rows.options()) ::
          {:ok, Ecto.Query.t()} | {:error, Rows.errors()}
  def export_query(table, opts \\ []),
    do: Rows.select(table, Keyword.update(opts, :sort, @oldest, &(&1 || @oldest)))

  @doc "Calls `fun` with each part of the rows of `export_query/2` as a CSV file. They never are all in memory."
  @spec export_csv(DataTable.t(), Ecto.Query.t(), acc, (iodata(), acc -> acc)) :: acc
        when acc: term()
  def export_csv(table, query, acc, fun) do
    query
    |> Blackboex.Csv.export(
      Csv.header(table),
      fn rows -> Enum.map(rows, &Csv.row(table, &1)) end,
      acc,
      fun
    )
  end

  @doc "Adds the rows of a CSV file, or none when something is wrong. The error is for people."
  @spec import_csv(DataTable.t(), binary()) :: {:ok, non_neg_integer()} | {:error, String.t()}
  def import_csv(table, content) do
    with {:ok, lines} <- Csv.parse(table, content),
         {:error, {index, errors}} <- insert_rows(table, Enum.map(lines, &elem(&1, 1))) do
      {line, _row} = Enum.at(lines, index - 1)
      problems = Enum.map_join(errors, "; ", fn {name, message} -> "#{name} #{message}" end)
      {:error, "line #{line}: #{problems}"}
    end
  end

  @spec operators() :: [String.t()]
  defdelegate operators, to: Rows
end
