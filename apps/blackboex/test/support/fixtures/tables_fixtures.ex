defmodule Blackboex.TablesFixtures do
  @moduledoc "Test helpers for the tables of a project."

  alias Blackboex.ProjectsFixtures
  alias Blackboex.Tables
  alias Blackboex.Tables.DataTable
  alias Blackboex.Tables.Row

  @doc """
  Creates a table. Options: `:project`, `:name` and `:columns`, by default `name` (required text),
  `email` (unique text), `age` (number) and `plan` (choice of free or paid).
  """
  @spec table_fixture(map()) :: DataTable.t()
  def table_fixture(attrs \\ %{}) do
    {project, attrs} = Map.pop_lazy(attrs, :project, &ProjectsFixtures.project_fixture/0)

    defaults = %{
      name: "Customers #{System.unique_integer([:positive])}",
      columns: [
        %{name: "name", required: true},
        %{name: "email", unique: true},
        %{name: "age", type: "number"},
        %{name: "plan", type: "choice", options: ["free", "paid"]}
      ]
    }

    {:ok, table} = Tables.create(project, Map.merge(defaults, attrs))
    table
  end

  @doc "Adds a row to a table."
  @spec row_fixture(DataTable.t(), map()) :: Row.t()
  def row_fixture(table, data) do
    {:ok, row} = Tables.insert_row(table, data)
    row
  end

  @doc "Named setup: a table in the project of the context."
  @spec create_table(map()) :: map()
  def create_table(%{project: project}), do: %{table: table_fixture(%{project: project})}
end
