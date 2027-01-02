defmodule Blackboex.FlowExecutor.Nodes.ConditionTest do
  use Blackboex.DataCase, async: true

  alias Blackboex.FlowExecutor.Nodes.Condition

  describe "run/3" do
    test "returns branch index 0 for true condition" do
      args = %{input: %{"status" => "ok"}, state: %{}}
      opts = [expression: ~s|if input["status"] == "ok", do: 0, else: 1|]

      assert {:ok, %{branch: 0, output: %{"status" => "ok"}, state: %{}}} =
               Condition.run(args, %{}, opts)
    end

    test "returns branch index 1 for false condition" do
      args = %{input: %{"status" => "error"}, state: %{}}
      opts = [expression: ~s|if input["status"] == "ok", do: 0, else: 1|]

      assert {:ok, %{branch: 1, output: %{"status" => "error"}, state: %{}}} =
               Condition.run(args, %{}, opts)
    end

    test "supports multi-branch with cond" do
      args = %{input: %{"level" => 3}, state: %{}}

      expression = """
      cond do
        input["level"] > 5 -> 0
        input["level"] > 2 -> 1
        true -> 2
      end
      """

      opts = [expression: expression]

      assert {:ok, %{branch: 1}} = Condition.run(args, %{}, opts)
    end

    test "can access state" do
      args = %{input: "data", state: %{"mode" => "fast"}}
      opts = [expression: ~s|if state["mode"] == "fast", do: 0, else: 1|]

      assert {:ok, %{branch: 0}} = Condition.run(args, %{}, opts)
    end

    test "returns error for non-integer result" do
      args = %{input: 1, state: %{}}
      opts = [expression: ~s["not_an_integer"]]

      assert {:error, "The condition must give the number of a way out" <> _} =
               Condition.run(args, %{}, opts)
    end

    test "returns error for negative integer" do
      args = %{input: 1, state: %{}}
      opts = [expression: "-1"]

      assert {:error, "The condition must give the number of a way out" <> _} =
               Condition.run(args, %{}, opts)
    end

    test "returns error on exception" do
      args = %{input: 1, state: %{}}
      opts = [expression: "String.to_integer(input)"]

      assert {:error, _reason} = Condition.run(args, %{}, opts)
    end

    test "tries again only after a timeout" do
      assert Condition.retry?("Stopped after 5 seconds, the time limit of the step")

      refute Condition.retry?(
               "The condition must give the number of a way out (0, 1, 2…), and it gave nothing"
             )
    end
  end
end
