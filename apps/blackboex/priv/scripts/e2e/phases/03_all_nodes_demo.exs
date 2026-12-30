defmodule E2E.Phase.AllNodesDemo do
  import E2E.Helpers

  def run(user, org) do
    IO.puts(cyan("\n▸ Phase 3: All Nodes Demo (auto-approve branch)"))

    demo_flow = create_and_activate_template("all_nodes_demo", "E2E AllNodes", user, org)

    results = [
      run_test("AllNodes: auto-approve with items", fn ->
        {:ok, resp} =
          webhook_post(demo_flow, %{
            "name" => "Demo",
            "email" => "demo@test.com",
            "items" => ["alpha", "beta", "gamma"],
            "needs_approval" => false
          })

        assert_status!(resp, 200)
        output = resp.body["output"]
        assert_eq!(output["greeting"], "Hello, Demo!", "greeting")

        assert_eq!(
          output["approval_status"],
          "auto_approved",
          "approval_status"
        )

        :ok
      end),
      run_test("AllNodes: auto-approve empty items", fn ->
        {:ok, resp} =
          webhook_post(demo_flow, %{
            "name" => "Empty",
            "needs_approval" => false
          })

        assert_status!(resp, 200)
        assert_eq!(resp.body["output"]["greeting"], "Hello, Empty!", "greeting")
        :ok
      end),
      run_test("AllNodes: execution has node records for all executed nodes", fn ->
        {:ok, resp} =
          webhook_post(demo_flow, %{
            "name" => "NodeCheck",
            "email" => "check@test.com",
            "items" => ["x"],
            "needs_approval" => false
          })

        assert_status!(resp, 200)
        exec = Blackboex.FlowExecutions.get_execution(resp.body["execution_id"])
        assert_eq!(exec.status, "completed", "execution status")

        # Auto-approve branch: start → prepare → condition → http_request → delay → sub_flow → end
        # Plus branch-gated nodes that get skipped
        node_types = Enum.map(exec.node_executions, & &1.node_type)

        assert_present!(
          Enum.find(node_types, &(&1 == "http_request")),
          "http_request node executed"
        )

        assert_present!(Enum.find(node_types, &(&1 == "delay")), "delay node executed")
        assert_present!(Enum.find(node_types, &(&1 == "sub_flow")), "sub_flow node executed")
        :ok
      end)
    ]

    results
  end

  def stress_scenarios, do: []
end
