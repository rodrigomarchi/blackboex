defmodule Blackboex.Samples.Manifest do
  @moduledoc """
  Single source of truth for platform samples.
  """

  alias Blackboex.Samples.{Api, Flow, Interface, Page, Playground}

  @version "2026-12-30.1"

  @type kind :: :api | :flow | :form | :chat | :page | :playground
  @type sample :: map()

  @spec version() :: String.t()
  def version, do: @version

  @spec list() :: [sample()]
  def list do
    Api.list() ++ Flow.list() ++ Interface.list() ++ Page.list() ++ Playground.list()
  end

  @spec list_by_kind(kind()) :: [sample()]
  def list_by_kind(kind) do
    Enum.filter(list(), &(&1.kind == kind))
  end

  @doc "The samples of a kind by category, in the given order. Empty categories are left out."
  @spec group_by_category(kind(), [String.t()]) :: [{String.t(), [sample()]}]
  def group_by_category(kind, order) do
    grouped = kind |> list_by_kind() |> Enum.group_by(& &1.category)
    for category <- order, samples = grouped[category], do: {category, samples}
  end

  @spec get_by_uuid(Ecto.UUID.t()) :: sample() | nil
  def get_by_uuid(sample_uuid) when is_binary(sample_uuid) do
    Enum.find(list(), &(&1.sample_uuid == sample_uuid))
  end

  @spec get_by_kind_and_id(kind(), String.t()) :: sample() | nil
  def get_by_kind_and_id(kind, id) when is_binary(id) do
    Enum.find(list_by_kind(kind), &(&1.id == id))
  end
end
