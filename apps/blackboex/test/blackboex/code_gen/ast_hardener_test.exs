defmodule Blackboex.CodeGen.ASTHardenerTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.CodeGen.ASTValidator

  defp run(code, bindings) do
    {:ok, ast} = ASTValidator.validate(code)
    {result, _bindings} = Code.eval_quoted(ast, bindings)
    result
  end

  test "an atom is never called" do
    for code <- [
          "m = :os; m.getenv",
          "hd([:os]).getenv",
          "get_in(m.getenv)",
          "put_in(m.getenv, 1)",
          "update_in(m.getenv, & &1)",
          "update_in(m.getenv.x, & &1)",
          "pop_in(m.getenv)"
        ] do
      error = catch_error(run(code, m: :os))
      assert %module{} = error
      assert module in [KeyError, ArgumentError, BadMapError, RuntimeError], inspect(error)
    end
  end

  test "maps and structs keep working" do
    data = %{a: %{b: 1}, list: [%{n: 2}]}

    assert run("data.a.b", data: data) == 1
    assert run("Enum.map(data.list, & &1.n)", data: data) == [2]
    assert run("date.year", date: ~D[2026-01-02]) == 2026
    assert run("put_in(data.a.b, 5).a.b", data: data) == 5
    assert run("update_in(data.a[:b], &(&1 + 1)).a.b", data: data) == 2
    assert run("get_in(data.a.b)", data: data) == 1
    assert run("get_in(data.a.b)", data: %{a: nil}) == nil
    assert run("get_in(data.a[:b])", data: data) == 1
    assert run("pop_in(data.a.b)", data: data) == {1, %{data | a: %{}}}
    assert run("get_and_update_in(data.a.b, &{&1, 9})", data: data) |> elem(0) == 1

    assert run("put_in(data.a, [:b], 7)", data: data.a |> then(&%{a: %{a: &1}})) == %{
             a: %{b: 1},
             b: 7
           }

    assert run("get_in(data, [:a, :b])", data: data) == 1
    assert run("case data do x when x.a.b == 1 -> :ok end", data: data) == :ok
    assert run("f = fn x -> x end; f.(data).a.b", data: data) == 1
  end

  test "a missing field raises the usual error" do
    assert_raise KeyError, ~r/key :x not found/, fn -> run("data.x", data: %{a: 1}) end
  end
end
