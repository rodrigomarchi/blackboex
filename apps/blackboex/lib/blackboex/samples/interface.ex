defmodule Blackboex.Samples.Interface do
  @moduledoc """
  Form and chat samples: the same starting points that people choose for a new form or chat, each
  with its flow and its table.
  """

  alias Blackboex.Interfaces
  alias Blackboex.Samples.Id

  @spec list() :: [map()]
  def list, do: samples(:form, "Forms") ++ samples(:chat, "Chats")

  defp samples(kind, category) do
    for starter <- Interfaces.starters(to_string(kind)) do
      starter
      |> Map.take([:id, :name, :description, :icon])
      |> Map.merge(%{kind: kind, category: category, sample_uuid: Id.uuid(kind, starter.id)})
    end
  end
end
