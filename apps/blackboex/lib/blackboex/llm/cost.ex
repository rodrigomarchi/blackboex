defmodule Blackboex.LLM.Cost do
  @moduledoc """
  Money of AI calls, always in millionths of a US dollar (`micros`). A short call costs much less
  than a cent, and thousands of them do not.

  As the type of a field it reads what a person writes, in dollars: `"12.50"` is `12_500_000`.
  """

  use Ecto.Type

  @micros 1_000_000
  # No project needs more, and the column has no room for any number
  @most 1_000_000

  @type t :: non_neg_integer()

  @doc "What a provider says that a call cost, in dollars."
  @spec from_dollars(term()) :: t() | nil
  def from_dollars(value) when is_number(value), do: max(round(value * @micros), 0)

  def from_dollars(value) when is_binary(value) do
    case Float.parse(value) do
      {dollars, ""} -> from_dollars(dollars)
      _no_number -> nil
    end
  end

  def from_dollars(_value), do: nil

  @doc """
  What tokens cost at the prices of a model, in dollars for each million. The input has the tokens
  of the cache. A model without prices costs 0.
  """
  @spec from_tokens(
          %{
            input: non_neg_integer(),
            output: non_neg_integer(),
            cache_read: non_neg_integer(),
            cache_write: non_neg_integer()
          },
          map() | nil
        ) :: t()
  def from_tokens(tokens, price) do
    price = price || %{}
    input = price[:input] || 0

    # A dollar for each million of tokens is a millionth of a dollar for each token
    round(
      max(tokens.input - tokens.cache_read - tokens.cache_write, 0) * input +
        tokens.cache_read * (price[:cache_read] || input) +
        tokens.cache_write * (price[:cache_write] || input) +
        tokens.output * (price[:output] || 0)
    )
  end

  @doc "As people read it: two decimals, and more only when the amount is less than a cent."
  @spec format(t() | nil) :: String.t()
  def format(micros) when micros in [nil, 0], do: "$0.00"
  def format(micros) when micros < 100, do: "<$0.0001"
  def format(micros) when micros < 10_000, do: "$" <> decimals(micros, 4)

  def format(micros) do
    [whole, cents] = micros |> decimals(2) |> String.split(".")
    "$" <> String.replace(whole, ~r/\B(?=(\d{3})+$)/, ",") <> "." <> cents
  end

  @doc "The value of a field where a person writes dollars."
  @spec to_dollars(t() | String.t() | nil) :: String.t()
  def to_dollars(nil), do: ""
  def to_dollars(written) when is_binary(written), do: written
  def to_dollars(micros), do: decimals(micros, 2)

  defp decimals(micros, count), do: :erlang.float_to_binary(micros / @micros, decimals: count)

  @impl true
  def type, do: :integer

  @impl true
  def cast(nil), do: {:ok, nil}
  def cast(micros) when is_integer(micros) and micros >= 0, do: {:ok, micros}

  def cast(written) when is_binary(written) do
    dollars = written |> String.trim() |> String.replace([",", "$"], "")

    case Float.parse(dollars) do
      {value, ""} when value >= 0.01 and value <= @most -> {:ok, from_dollars(value)}
      _other -> {:error, message: "must be an amount in dollars, such as 25 or 12.50"}
    end
  end

  def cast(_value), do: :error

  @impl true
  def load(micros), do: {:ok, micros}

  @impl true
  def dump(micros) when is_integer(micros), do: {:ok, micros}
  def dump(_value), do: :error
end
