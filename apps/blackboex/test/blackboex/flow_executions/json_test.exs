defmodule Blackboex.FlowExecutions.JsonTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.FlowExecutions.Json

  test "atoms and dates become text" do
    assert Json.normalize(%{status: :ok, on: ~D[2026-01-02], n: 1.5, list: [nil, true]}) ==
             {:ok, %{"status" => "ok", "on" => "2026-01-02", "n" => 1.5, "list" => [nil, true]}}
  end

  test "refuses what JSON or the database cannot keep" do
    for value <- [{1, 2}, self(), <<255>>, "a" <> <<0>>, %{"k" => [<<0>>]}],
        do: assert({:error, _message} = Json.normalize(value))
  end

  test "refuses more levels than the database can read" do
    nested = fn levels -> Enum.reduce(1..levels, 1, fn _level, value -> [value] end) end
    assert {:ok, _value} = Json.normalize(nested.(400))
    assert {:error, "the value has more than 500 levels"} = Json.normalize(nested.(600))
    assert {:error, _message} = Json.normalize(%{"a" => %{"b" => nested.(600)}})
  end

  test "keeps text that only looks like a null character" do
    assert Json.normalize(~S(\u0000)) == {:ok, ~S(\u0000)}
  end
end
