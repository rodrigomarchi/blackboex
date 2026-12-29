defmodule Blackboex.FlowExecutor.TemplatesDataTest do
  @moduledoc """
  An API answer or a webhook replaces the input of the next node. What a template needs
  after that must be in the state.
  """
  use Blackboex.DataCase, async: true

  @moduletag :integration

  alias Blackboex.FlowExecutor
  alias Blackboex.FlowHttpStub

  setup do
    test_pid = self()

    Req.Test.stub(FlowHttpStub, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      send(test_pid, {:sent, body})
      Req.Test.json(conn, %{})
    end)
  end

  test "llm_router keeps the prompt in each tier" do
    flow = active_flow_fixture("llm_router")

    for tier <- ["high", "standard", "low"] do
      input = %{"prompt" => "Say hi", "task_type" => "chat", "budget_tier" => tier}
      assert {:ok, %{output: %{"response" => response}}} = FlowExecutor.execute_sync(flow, input)
      assert response =~ "Say hi"
    end
  end

  test "approval_with_timeout sends the reminder to the approver" do
    input = %{
      "request_title" => "New laptop",
      "requester" => "Bob",
      "amount" => 900,
      "approver_email" => "ana@example.com"
    }

    {:ok, %{halted: true, execution_id: id}} =
      "approval_with_timeout" |> active_flow_fixture() |> FlowExecutor.execute_sync(input)

    assert_received {:sent, _request}

    assert {:ok, %{halted: true}} =
             FlowExecutor.resume(id, "approval_response", %{"timed_out" => true})

    assert_received {:sent, reminder}

    assert %{"to" => "ana@example.com", "subject" => "REMINDER: New laptop" <> _} =
             Jason.decode!(reminder)

    assert {:ok, %{output: %{"decision" => "approved", "approved_by" => "ana@example.com"}}} =
             FlowExecutor.resume(id, "approval_response", %{"approved" => true})
  end

  test "all_nodes_demo returns the answer of the approver" do
    flow = active_flow_fixture("all_nodes_demo")

    for {answer, status} <- [
          {%{"approved" => true}, "approved"},
          {%{"approved" => false}, "rejected"},
          {%{"timed_out" => true}, "timed_out"}
        ] do
      input = %{"name" => "Ana", "items" => ["a"], "needs_approval" => true}
      {:ok, %{halted: true, execution_id: id}} = FlowExecutor.execute_sync(flow, input)

      assert {:ok, %{output: %{"approval_status" => ^status, "processed_items" => ["A"]}}} =
               FlowExecutor.resume(id, "approval", answer)
    end
  end
end
