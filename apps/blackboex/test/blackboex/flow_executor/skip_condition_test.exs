defmodule Blackboex.FlowExecutor.SkipConditionTest do
  @moduledoc "Tests skip_condition on nodes — skips execution when expression is true."
  use Blackboex.DataCase, async: true

  alias Blackboex.FlowExecutor
  alias Blackboex.FlowExecutor.BlackboexFlow
  alias Blackboex.Flows

  # Helper to build a simple flow: start → elixir_code(with skip_condition) → end
  defp build_flow_with_skip(code, skip_condition) do
    linear_definition([{"elixir_code", %{"code" => code, "skip_condition" => skip_condition}}])
  end

  setup do
    {user, org} = user_and_org_fixture()
    %{user: user, org: org}
  end

  describe "skip_condition skips node when true" do
    test "node is skipped, input passes through", %{user: user, org: org} do
      definition =
        build_flow_with_skip(
          ~s|String.upcase(input["name"])|,
          ~s|input["skip"] == true|
        )

      {:ok, flow} =
        Flows.create_flow(%{
          name: "Skip Test",
          organization_id: org.id,
          project_id: Blackboex.Projects.get_default_project(org.id).id,
          user_id: user.id,
          definition: definition
        })

      # skip=true → code node should be skipped, input passes through
      assert {:ok, result} = FlowExecutor.run(flow, %{"name" => "test", "skip" => true})
      # The output should be the raw input (not upcased), since the node was skipped
      output = extract_output(result)
      refute output == "TEST"
    end

    test "node executes normally when skip_condition is false", %{user: user, org: org} do
      definition =
        build_flow_with_skip(
          ~s|String.upcase(input["name"])|,
          ~s|input["skip"] == true|
        )

      {:ok, flow} =
        Flows.create_flow(%{
          name: "No Skip Test",
          organization_id: org.id,
          project_id: Blackboex.Projects.get_default_project(org.id).id,
          user_id: user.id,
          definition: definition
        })

      # skip=false → code node executes normally
      assert {:ok, result} = FlowExecutor.run(flow, %{"name" => "test", "skip" => false})
      output = extract_output(result)
      assert output == "TEST"
    end
  end

  describe "skip_condition absent" do
    test "node executes normally when no skip_condition", %{user: user, org: org} do
      definition =
        linear_definition([{"elixir_code", %{"code" => ~s|String.upcase(input["name"])|}}])

      {:ok, flow} =
        Flows.create_flow(%{
          name: "No Skip Condition",
          organization_id: org.id,
          project_id: Blackboex.Projects.get_default_project(org.id).id,
          user_id: user.id,
          definition: definition
        })

      assert {:ok, result} = FlowExecutor.run(flow, %{"name" => "test"})
      output = extract_output(result)
      assert output == "TEST"
    end
  end

  describe "BlackboexFlow validation" do
    test "accepts valid skip_condition string" do
      definition = build_flow_with_skip(~s|input|, ~s|true|)
      assert :ok = BlackboexFlow.validate(definition)
    end

    test "rejects non-string skip_condition" do
      definition = build_flow_with_skip(~s|input|, 123)
      assert {:error, msg} = BlackboexFlow.validate(definition)
      assert msg =~ "skip_condition"
    end
  end

  describe "undo/4 delegation" do
    test "delegates undo to inner impl" do
      alias Blackboex.FlowExecutor.Nodes.SkipCondition

      value = %{output: "result", state: %{}}
      args = %{prev_result: %{output: "input", state: %{}}}

      opts = [
        impl: Blackboex.FlowExecutor.Nodes.ElixirCode,
        impl_options: [undo_code: ~s|{input, state}|, timeout_ms: 5_000],
        skip_expression: "false"
      ]

      assert :ok = SkipCondition.undo(value, args, %{}, opts)
    end

    test "returns :ok when impl has no undo" do
      alias Blackboex.FlowExecutor.Nodes.SkipCondition

      value = %{output: "result", state: %{}}
      args = %{prev_result: %{output: "input", state: %{}}}

      opts = [
        impl: Blackboex.FlowExecutor.Nodes.Start,
        impl_options: [],
        skip_expression: "false"
      ]

      assert :ok = SkipCondition.undo(value, args, %{}, opts)
    end
  end

  defp extract_output(%{output: output}), do: output
  defp extract_output(result) when is_map(result), do: result
end
