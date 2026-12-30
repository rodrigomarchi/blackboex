defmodule Blackboex.Tables.DataTable do
  @moduledoc """
  A table of a project. People, flows, agents and APIs read and write its rows.

  Its columns are data, not columns of PostgreSQL: `Blackboex.Tables.Row` keeps each row as JSON.
  The `slug` is the name in code, and does not change with the name.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Blackboex.Slug
  alias Blackboex.Tables.Column

  @type t :: %__MODULE__{}
  @max_columns 50

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "data_tables" do
    field :name, :string
    field :slug, :string
    field :description, :string
    embeds_many :columns, Column, on_replace: :delete

    belongs_to :organization, Blackboex.Organizations.Organization
    belongs_to :project, Blackboex.Projects.Project

    timestamps(type: :utc_datetime_usec)
  end

  @doc "The project comes from the struct, never from a form."
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(table, attrs) do
    table
    |> cast(attrs, [:name, :description])
    |> validate_required([:name, :organization_id, :project_id])
    |> validate_length(:name, max: 80)
    |> validate_length(:description, max: 1_000)
    |> Slug.put(:name)
    |> cast_embed(:columns, required: true)
    |> validate_length(:columns, max: @max_columns)
    |> check_names()
    |> unique_constraint(:name,
      name: :data_tables_project_id_slug_index,
      message: "is already the name of another table"
    )
    |> foreign_key_constraint(:project_id)
  end

  defp check_names(changeset) do
    names = for column <- get_embed(changeset, :columns, :struct), column.name, do: column.name

    case names -- Enum.uniq(names) do
      [] -> changeset
      [name | _more] -> add_error(changeset, :columns, "there are two columns named #{name}")
    end
  end
end
