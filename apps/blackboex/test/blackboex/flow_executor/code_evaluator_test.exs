defmodule Blackboex.FlowExecutor.CodeEvaluatorTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.FlowExecutor.CodeEvaluator
  alias Blackboex.FlowExecutor.{NodeRunner, ParsedNode}
  alias Blackboex.FlowExecutor.Nodes.{Condition, Debug, Fail, ForEach}

  @escape ~S|System.put_env("BLACKBOEX_ESCAPED", "1")|

  test "evaluates with bindings" do
    assert CodeEvaluator.eval!(~S|input["a"] + state.b|, input: %{"a" => 1}, state: %{b: 2}) == 3
  end

  test "raises for code outside the allowlist" do
    assert_raise ArgumentError, ~r/System is not allowed/, fn ->
      CodeEvaluator.eval!(@escape, [])
    end
  end

  test "no node runs code outside the allowlist" do
    args = %{input: %{}, state: %{}}

    Condition.run(args, %{}, expression: @escape)
    Debug.run(args, %{}, expression: @escape)
    Fail.run(args, %{}, message: @escape)
    ForEach.run(args, %{}, source_expression: @escape, body_code: "1")
    ForEach.run(args, %{}, source_expression: "[1]", body_code: @escape)

    skipped = %ParsedNode{
      id: "n1",
      type: :debug,
      position: nil,
      data: %{"skip_condition" => @escape}
    }

    NodeRunner.run(skipped, args, %{})

    assert System.get_env("BLACKBOEX_ESCAPED") == nil
  end
end
