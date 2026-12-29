defmodule Blackboex.FlowExecutions.Json do
  @moduledoc """
  Any JSON value: the inputs and outputs of flows and nodes.

  A value becomes JSON as soon as it is produced. So a flow sees the same data when it runs
  without a stop and when it continues later from the database.
  """

  use Ecto.Type

  # PostgreSQL refuses this character in JSON
  @null_character ~r/(?<!\\)(\\\\)*\\u0000/

  @doc "The value as it comes back from the database: text keys, no atoms or structs."
  @spec normalize(term()) :: {:ok, term()} | {:error, String.t()}
  def normalize(value) do
    encoded = Jason.encode!(value)

    if encoded =~ @null_character,
      do: {:error, "the value has a null character"},
      else: {:ok, Jason.decode!(encoded)}
  rescue
    error in [Protocol.UndefinedError, Jason.EncodeError] ->
      {:error, "the value cannot be saved as JSON: #{Exception.message(error)}"}
  end

  @impl true
  @spec type() :: :map
  def type, do: :map

  @impl true
  @spec cast(term()) :: {:ok, term()} | {:error, keyword()}
  def cast(value) do
    with {:error, message} <- normalize(value), do: {:error, message: message}
  end

  @impl true
  @spec load(term()) :: {:ok, term()}
  def load(value), do: {:ok, value}

  @impl true
  @spec dump(term()) :: {:ok, term()}
  def dump(value), do: {:ok, value}
end
