defmodule Blackboex.Tables.Row do
  @moduledoc "A row of a table: `data` has the values by the name of the column, without the empty ones."

  use Ecto.Schema

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "data_rows" do
    field :data, :map, default: %{}
    belongs_to :table, Blackboex.Tables.DataTable

    timestamps(type: :utc_datetime_usec)
  end

  @doc "The row as a flow, an agent or an API sees it."
  @spec to_map(t()) :: map()
  def to_map(row) do
    Map.merge(row.data, %{
      "id" => row.id,
      "inserted_at" => DateTime.to_iso8601(row.inserted_at),
      "updated_at" => DateTime.to_iso8601(row.updated_at)
    })
  end
end
