defmodule Blackboex.FlowExecutor.Nodes.HelpersTest do
  use Blackboex.DataCase, async: true

  alias Blackboex.FlowExecutor.Nodes.Helpers

  describe "execute_with_timeout/2" do
    test "returns ok result when function succeeds within timeout" do
      result = Helpers.execute_with_timeout(fn -> {:ok, 42} end, 1_000)
      assert {:ok, 42} = result
    end

    test "propagates error result from function" do
      result = Helpers.execute_with_timeout(fn -> {:error, "something went wrong"} end, 1_000)
      assert {:error, "something went wrong"} = result
    end

    test "returns timeout error when function exceeds deadline" do
      result =
        Helpers.execute_with_timeout(
          fn ->
            :timer.sleep(5_000)
            {:ok, :never}
          end,
          50
        )

      assert {:error, "Stopped after 50ms, the time limit of the step"} = result
    end
  end
end
