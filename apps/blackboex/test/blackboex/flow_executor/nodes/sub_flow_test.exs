defmodule Blackboex.FlowExecutor.Nodes.SubFlowTest do
  use Blackboex.DataCase, async: false

  alias Blackboex.FlowExecutor.Nodes
  alias Blackboex.FlowExecutor.Nodes.SubFlow
  alias Blackboex.FlowExecutor.ParsedNode
  alias Blackboex.Flows

  # Minimal flow definition: start → end (passes input through unchanged)
  defp passthrough_definition do
    linear_definition()
  end

  # Flow definition: start → elixir_code → end, uppercases a string input
  defp upcase_definition do
    linear_definition([{"elixir_code", %{"code" => "String.upcase(input)"}}])
  end

  setup do
    {user, org} = user_and_org_fixture()
    sub_flow = flow_fixture(%{user: user, org: org, definition: passthrough_definition()})
    parent = flow_execution_fixture(%{flow: flow_fixture(%{user: user, org: org})})

    context = %{
      project_id: sub_flow.project_id,
      execution_id: parent.id,
      node_id: "n2",
      depth: 0
    }

    %{org: org, sub_flow: sub_flow, context: context}
  end

  test "a flow that calls the AI has time, unless the step says another one" do
    for {data, timeout} <- [{%{}, 600_000}, {%{"timeout_ms" => 5_000}, 5_000}] do
      {SubFlow, options} =
        Nodes.fetch(%ParsedNode{id: "n2", type: :sub_flow, position: %{}, data: data})

      assert options[:timeout_ms] == timeout
    end
  end

  describe "run/3 — happy path" do
    test "executes sub-flow and returns result wrapped in parent state", %{
      context: context,
      sub_flow: sub_flow
    } do
      args = %{input: "hello", state: %{}}
      opts = [flow_id: sub_flow.id, timeout_ms: 5_000]
      assert {:ok, %{output: output, state: state}} = SubFlow.run(args, context, opts)
      assert state["sub_flow_result"] == output
    end

    test "sub-flow output replaces current input in result", %{
      context: context,
      sub_flow: sub_flow
    } do
      {:ok, sub_flow} = Flows.update_definition(sub_flow, upcase_definition())

      args = %{input: "hello", state: %{}}
      opts = [flow_id: sub_flow.id, timeout_ms: 5_000]
      assert {:ok, %{output: "HELLO", state: state}} = SubFlow.run(args, context, opts)
      assert state["sub_flow_result"] == "HELLO"
    end

    test "state preservation: parent state is preserved and sub_flow_result added", %{
      context: context,
      sub_flow: sub_flow
    } do
      args = %{input: "data", state: %{"existing_key" => "preserved"}}
      opts = [flow_id: sub_flow.id, timeout_ms: 5_000]
      assert {:ok, %{state: state}} = SubFlow.run(args, context, opts)
      assert state["existing_key"] == "preserved"
      assert Map.has_key?(state, "sub_flow_result")
    end

    test "accepts input from first-node shape (no prev_result)", %{
      context: context,
      sub_flow: sub_flow
    } do
      args = %{input: "first_node_input", state: %{}}
      opts = [flow_id: sub_flow.id, timeout_ms: 5_000]
      assert {:ok, %{output: _, state: state}} = SubFlow.run(args, context, opts)
      assert Map.has_key?(state, "sub_flow_result")
    end
  end

  describe "run/3 — input_mapping" do
    test "with empty input_mapping, current input is passed through", %{
      context: context,
      sub_flow: sub_flow
    } do
      args = %{input: %{"name" => "alice"}, state: %{}}
      opts = [flow_id: sub_flow.id, timeout_ms: 5_000, input_mapping: %{}]
      assert {:ok, %{state: state}} = SubFlow.run(args, context, opts)
      assert Map.has_key?(state, "sub_flow_result")
    end

    test "input_mapping expressions are evaluated to build sub-flow payload", %{
      context: context,
      sub_flow: sub_flow
    } do
      # passthrough sub-flow returns whatever payload is passed in
      args = %{input: %{"name" => "alice"}, state: %{"greeting" => "hi"}}
      # Build payload as a map using expressions referencing input and state
      opts = [
        flow_id: sub_flow.id,
        timeout_ms: 5_000,
        input_mapping: %{
          "forwarded_name" => ~s(input["name"]),
          "forwarded_greeting" => ~s(state["greeting"])
        }
      ]

      assert {:ok, %{state: state}} = SubFlow.run(args, context, opts)
      # sub_flow_result is the passthrough output: the mapped payload
      assert state["sub_flow_result"]["forwarded_name"] == "alice"
      assert state["sub_flow_result"]["forwarded_greeting"] == "hi"
    end

    test "input_mapping with bad expression returns error", %{
      context: context,
      sub_flow: sub_flow
    } do
      args = %{input: "data", state: %{}}

      opts = [
        flow_id: sub_flow.id,
        timeout_ms: 5_000,
        input_mapping: %{"key" => "this is not valid elixir !!@#"}
      ]

      assert {:error, reason} = SubFlow.run(args, context, opts)
      assert reason =~ "input_mapping evaluation failed"
    end
  end

  describe "run/3 — error cases" do
    test "returns error when flow_id references a non-existent flow", %{context: context} do
      args = %{input: "data", state: %{}}
      opts = [flow_id: Ecto.UUID.generate(), timeout_ms: 5_000]
      assert {:error, reason} = SubFlow.run(args, context, opts)
      assert reason =~ "sub-flow not found"
    end

    test "returns error when the flow is in another project", %{sub_flow: sub_flow} do
      args = %{input: "data", state: %{}}
      opts = [flow_id: sub_flow.id, timeout_ms: 5_000]
      context = %{project_id: project_fixture().id}

      assert {:error, reason} = SubFlow.run(args, context, opts)
      assert reason =~ "sub-flow not found"
    end
  end

  describe "run/3 — depth limit" do
    test "returns error when the flow is already five levels deep", %{
      context: context,
      sub_flow: sub_flow
    } do
      args = %{input: "data", state: %{}}
      opts = [flow_id: sub_flow.id, timeout_ms: 5_000]
      assert {:error, reason} = SubFlow.run(args, %{context | depth: 5}, opts)
      assert reason =~ "depth limit exceeded"
    end
  end

  describe "run/3 — timeout" do
    test "returns error when sub-flow exceeds timeout_ms", %{context: context} do
      # Build a slow sub-flow with a sleep code node
      slow_definition =
        linear_definition([
          {"elixir_code", %{"code" => ":timer.sleep(5000); input", "timeout_ms" => 10_000}}
        ])

      {user, org} = user_and_org_fixture()
      slow_flow = flow_fixture(%{user: user, org: org, definition: slow_definition})

      args = %{input: "data", state: %{}}
      opts = [flow_id: slow_flow.id, timeout_ms: 100]
      context = %{context | project_id: slow_flow.project_id}

      assert {:error, reason} = SubFlow.run(args, context, opts)
      assert reason =~ "timed out"
    end
  end
end
