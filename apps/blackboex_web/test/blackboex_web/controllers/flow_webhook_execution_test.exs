defmodule BlackboexWeb.FlowWebhookExecutionTest do
  use BlackboexWeb.ConnCase, async: true

  describe "GET /webhooks/flows/:org_id/:project_id/:flow_slug/executions/:execution_id" do
    setup do
      {user, org} = user_and_org_fixture()
      flow = flow_fixture(%{user: user, org: org})
      execution = flow_execution_fixture(%{flow: flow, input: %{"x" => 1}})
      %{flow: flow, execution: execution}
    end

    test "returns 200 with execution data", %{conn: conn, flow: flow, execution: execution} do
      conn = get(conn, execution_path(flow, execution.id))

      resp = json_response(conn, 200)
      assert resp["data"]["id"] == execution.id
      assert resp["data"]["status"] == "pending"
      assert resp["data"]["input"] == %{"x" => 1}
    end

    test "returns 404 for non-existent execution", %{conn: conn, flow: flow} do
      conn = get(conn, execution_path(flow, Ecto.UUID.generate()))
      assert json_response(conn, 404) == %{"error" => "not found"}
    end

    test "returns 404 for execution from another flow", %{conn: conn, flow: flow} do
      other_execution = flow_execution_fixture()
      conn = get(conn, execution_path(flow, other_execution.id))
      assert json_response(conn, 404) == %{"error" => "not found"}
    end
  end

  defp execution_path(flow, execution_id) do
    "/webhooks/flows/#{flow.organization_id}/#{flow.project_id}/#{flow.slug}/executions/#{execution_id}"
  end
end
