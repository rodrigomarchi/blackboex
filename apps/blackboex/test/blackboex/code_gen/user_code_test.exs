defmodule Blackboex.CodeGen.UserCodeTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.CodeGen.UserCode

  test "parse/1 returns the AST or what is wrong" do
    assert {:ok, {:+, _meta, [1, 2]}} = UserCode.parse("1 + 2")
    assert {:error, message} = UserCode.parse("def (")
    assert is_binary(message)
  end

  test "parse/1 creates no atom when a source has too many names" do
    prefix = "never_seen_#{System.unique_integer([:positive])}"
    code = Enum.map_join(1..1001, "\n", &":#{prefix}_#{&1}")

    assert {:error, message} = UserCode.parse(code)
    assert message =~ "too many unique atoms"
    assert_raise ArgumentError, fn -> String.to_existing_atom("#{prefix}_1") end
  end

  test "parse/1 counts a repeated name once" do
    assert {:ok, _ast} = UserCode.parse(String.duplicate("name = 1\n", 2000))
  end

  test "eval/3 returns the value" do
    {:ok, ast} = UserCode.parse("x * 2")
    assert UserCode.eval(ast, x: 21) == 42
  end
end
