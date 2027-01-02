defmodule BlackboexWeb.FlowWebhookResumeTest do
  @moduledoc "Flows that wait for a webhook, from the outside: start, resume, and see the result."
  use BlackboexWeb.ConnCase, async: true

  @moduletag :integration

  defp start(flow, input), do: build_conn() |> webhook_post(flow, input) |> json_response(200)

  defp resume(url, payload) do
    build_conn()
    |> put_req_header("content-type", "application/json")
    |> post(url, Jason.encode!(payload))
  end

  describe "a flow with one wait" do
    setup do
      flow = flow_fixture()

      flow =
        set_definition!(
          flow,
          linear_definition([
            {"elixir_code", %{"code" => ~s|{input, Map.put(state, "id", input["id"])}|}},
            {"webhook_wait", %{"event_type" => "order paid"}},
            {"elixir_code", %{"code" => ~s|%{"id" => state["id"], "paid" => input["paid"]}|}}
          ])
        )

      {:ok, flow} = Blackboex.Flows.activate_flow(flow)
      %{flow: flow}
    end

    test "answers with the URL that continues it", %{flow: flow} do
      assert %{"status" => "halted", "resume_url" => url, "execution_id" => id} =
               start(flow, %{"id" => 7})

      assert "http://" <> _ = url
      assert url =~ "/resume/order%20paid"

      # Who does not get this answer finds it here, and the flow itself knows it
      status = String.replace(url, ~r{/resume/.*}, "")
      assert %{"data" => data} = build_conn() |> get(status) |> json_response(200)
      assert data["resume_url"] == url
      state = hd(data["node_executions"])["output"]["state"]
      assert state["resume_url"] <> "/order%20paid" == url

      assert %{"output" => %{"id" => 7, "paid" => true}, "execution_id" => ^id} =
               url |> resume(%{"paid" => true}) |> json_response(200)
    end

    test "refuses an event it does not wait for, and one that came twice", %{flow: flow} do
      %{"resume_url" => url} = start(flow, %{"id" => 7})

      other = String.replace(url, "order%20paid", "other")

      assert %{"error" => "the execution does not wait" <> _} =
               other |> resume(%{}) |> json_response(404)

      assert url |> resume(%{}) |> json_response(200)
      assert url |> resume(%{}) |> json_response(404)
    end

    test "does not take the event of an execution of another flow", %{flow: flow} do
      %{"execution_id" => id, "resume_url" => url} = start(flow, %{"id" => 7})
      other = start(active_flow_fixture("escalation_approval"), approval())
      foreign = String.replace(other["resume_url"], other["execution_id"], id)

      assert foreign |> resume(%{}) |> json_response(404)
      assert url |> resume(%{}) |> json_response(200)
    end
  end

  defp approval,
    do: %{
      "request" => "Laptop",
      "amount" => 500,
      "auto_approve_below" => 100,
      "requester" => "Bob"
    }

  test "the escalation template ends with the decision of the other system" do
    %{"resume_url" => url} = start(active_flow_fixture("escalation_approval"), approval())

    assert %{"output" => %{"decision" => "rejected", "approved_by" => "bia"}} =
             url
             |> resume(%{"decision" => "rejected", "approved_by" => "bia"})
             |> json_response(200)
  end

  test "a flow that waits for a person has no URL to continue it" do
    answer = start(active_flow_fixture("approval_workflow"), approval())
    assert %{"status" => "halted", "status_url" => url} = answer
    refute Map.has_key?(answer, "resume_url")

    assert url |> Kernel.<>("/resume/approval") |> resume(%{}) |> json_response(404)
    assert %{"data" => %{"status" => "halted"}} = build_conn() |> get(url) |> json_response(200)
  end
end
