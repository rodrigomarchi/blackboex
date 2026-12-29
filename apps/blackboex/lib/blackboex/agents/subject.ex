defmodule Blackboex.Agents.Subject do
  @moduledoc """
  What an agent works on: an API, a flow, a page or a playground. A row that belongs to a
  subject has its type and one foreign key.
  """

  import Ecto.Changeset

  @foreign_keys %{api: :api_id, flow: :flow_id, page: :page_id, playground: :playground_id}
  @types Map.keys(@foreign_keys)

  @type type :: :api | :flow | :page | :playground

  @spec types() :: [type()]
  def types, do: @types

  @doc "Adds the foreign key of the subject to the attributes."
  @spec put_foreign_key(map(), type(), Ecto.UUID.t()) :: map()
  def put_foreign_key(attrs, type, id), do: Map.put(attrs, Map.fetch!(@foreign_keys, type), id)

  @doc "Requires the foreign key of the subject type, and only that one."
  @spec validate(Ecto.Changeset.t()) :: Ecto.Changeset.t()
  def validate(changeset) do
    case get_field(changeset, :subject_type) do
      type when is_map_key(@foreign_keys, type) ->
        {expected, others} = Map.pop!(@foreign_keys, type)

        changeset
        |> validate_required([expected])
        |> require_absent(Map.values(others), type)

      _missing ->
        changeset
    end
  end

  defp require_absent(changeset, fields, type) do
    Enum.reduce(fields, changeset, fn field, acc ->
      if get_field(acc, field),
        do: add_error(acc, field, "must be empty for subject_type #{type}"),
        else: acc
    end)
  end
end
