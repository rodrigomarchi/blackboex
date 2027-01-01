defmodule Blackboex.LLM.CostTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.LLM.Cost

  test "the price of tokens, with the ones of the cache apart" do
    price = %{input: 4.0, output: 20.0, cache_read: 0.2, cache_write: 5.0}
    tokens = %{input: 1_000, output: 100, cache_read: 600, cache_write: 200}

    assert Cost.from_tokens(tokens, price) == 800 + 2_000 + 120 + 1_000
    # Without a price of its own, the cache costs the same as the rest
    assert Cost.from_tokens(tokens, %{input: 4.0, output: 20.0}) == 6_000
    assert Cost.from_tokens(tokens, %{}) == 0
    assert Cost.from_tokens(tokens, nil) == 0
  end

  test "keeps what a short call costs" do
    assert Cost.from_dollars(0.000123) == 123
    assert Cost.from_dollars("0.02") == 20_000
    assert Cost.from_dollars(2) == 2_000_000
    assert Cost.from_dollars(-1.0) == 0
    assert Cost.from_dollars(nil) == nil
    assert Cost.from_dollars("free") == nil
  end

  test "is written as people read it" do
    assert Cost.format(nil) == "$0.00"
    assert Cost.format(0) == "$0.00"
    assert Cost.format(5) == "<$0.0001"
    assert Cost.format(1_234) == "$0.0012"
    assert Cost.format(1_230_000) == "$1.23"
    assert Cost.format(1_234_567_890_000) == "$1,234,567.89"
  end

  test "reads what a person writes, in dollars" do
    assert Cost.cast("12.50") == {:ok, 12_500_000}
    assert Cost.cast(" $1,200 ") == {:ok, 1_200_000_000}
    assert Cost.cast(nil) == {:ok, nil}
    assert Cost.to_dollars(12_500_000) == "12.50"
    assert Cost.to_dollars("12.5x") == "12.5x"

    for wrong <- ["0", "-3", "0.001", "ten", "5 USD", "99999999"],
        do: assert({:error, message: "must be an amount" <> _rest} = Cost.cast(wrong))
  end
end
