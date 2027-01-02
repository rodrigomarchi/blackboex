defmodule Blackboex.FlowExecutionsTest do
  use Blackboex.DataCase, async: true

  alias Blackboex.Files
  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutions.FlowExecution
  alias Blackboex.FlowExecutions.NodeExecution
  alias Blackboex.Projects.Project

  setup [:create_user_and_org, :create_flow]

  describe "create_execution/2" do
    test "creates a pending execution for a flow", %{flow: flow} do
      assert {:ok, %FlowExecution{} = exec} = FlowExecutions.create_execution(flow)
      assert exec.flow_id == flow.id
      assert exec.organization_id == flow.organization_id
      assert exec.status == "pending"
      assert exec.input == %{}
      assert exec.shared_state == %{}
      assert is_nil(exec.output)
    end

    test "stores input data", %{flow: flow} do
      input = %{"key" => "value"}
      assert {:ok, exec} = FlowExecutions.create_execution(flow, input)
      assert exec.input == input
    end
  end

  describe "get_execution/1" do
    test "has its nodes in the order they started", %{flow: flow} do
      execution = flow_execution_fixture(%{flow: flow})

      # The parts of these dates are in another order than the dates
      for {id, time} <- [n2: ~U[2027-01-01 00:00:00.000005Z], n1: ~U[2026-12-31 23:59:59.900000Z]] do
        %{flow_execution: execution, node_id: "#{id}"}
        |> node_execution_fixture()
        |> Ecto.Changeset.change(inserted_at: time)
        |> Repo.update!()
      end

      nodes = FlowExecutions.get_execution(execution.id).node_executions
      assert Enum.map(nodes, & &1.node_id) == ["n1", "n2"]
    end

    test "returns execution with preloaded node_executions", %{flow: flow} do
      {:ok, exec} = FlowExecutions.create_execution(flow)

      _node = FlowExecutions.start_node_execution(exec.id, "n1", :http_request)

      found = FlowExecutions.get_execution(exec.id)
      assert found.id == exec.id
      assert length(found.node_executions) == 1
      assert hd(found.node_executions).node_id == "n1"
    end

    test "returns nil for nonexistent id" do
      assert is_nil(FlowExecutions.get_execution(Ecto.UUID.generate()))
    end
  end

  describe "list_executions_for_flow/1" do
    test "returns executions for the flow", %{flow: flow} do
      {:ok, _exec1} = FlowExecutions.create_execution(flow)
      {:ok, _exec2} = FlowExecutions.create_execution(flow, %{"run" => 2})

      results = FlowExecutions.list_executions_for_flow(flow.id)
      assert length(results) == 2
    end

    test "returns empty list for flow with no executions", %{flow: _flow} do
      other_flow = flow_fixture()
      assert [] == FlowExecutions.list_executions_for_flow(other_flow.id)
    end
  end

  describe "the history of a flow" do
    setup %{flow: flow} do
      for {status, n} <- Enum.with_index(~w(completed failed halted pending running completed)) do
        flow_execution_fixture(%{flow: flow})
        |> Ecto.Changeset.change(
          status: status,
          inserted_at: DateTime.add(DateTime.utc_now(), -n, :minute)
        )
        |> Repo.update!()
      end

      :ok
    end

    test "has a filter by status, and the last ones come first", %{flow: flow} do
      statuses = fn filter ->
        flow.id |> FlowExecutions.list_executions_for_flow(filter) |> Enum.map(& &1.status)
      end

      assert statuses.("all") == ~w(completed failed halted pending running completed)
      assert statuses.("completed") == ~w(completed completed)
      assert statuses.("failed") == ~w(failed)
      assert statuses.("waiting") == ~w(halted)
      assert statuses.("running") == ~w(pending running)
    end

    test "counts each filter", %{flow: flow} do
      assert FlowExecutions.count_executions_for_flow(flow.id) == %{
               "all" => 6,
               "completed" => 2,
               "failed" => 1,
               "waiting" => 1,
               "running" => 2
             }
    end

    test "comes by page", %{flow: flow} do
      for _n <- 1..25, do: flow_execution_fixture(%{flow: flow})

      assert length(FlowExecutions.list_executions_for_flow(flow.id, "all", 1)) == 25
      assert length(FlowExecutions.list_executions_for_flow(flow.id, "all", 2)) == 6
      assert FlowExecutions.list_executions_for_flow(flow.id, "all", 3) == []
      assert FlowExecutions.pages(31) == 2
      assert FlowExecutions.pages(0) == 1
    end
  end

  describe "complete_execution/3" do
    test "marks execution as completed with output and duration", %{flow: flow} do
      {:ok, exec} = FlowExecutions.create_execution(flow)
      output = %{"result" => "success"}

      assert {:ok, completed} = FlowExecutions.complete_execution(exec, output, 150)
      assert completed.status == "completed"
      assert completed.output == output
      assert completed.duration_ms == 150
      assert %DateTime{} = completed.finished_at
    end
  end

  describe "fail_execution/2" do
    test "marks execution as failed with error message", %{flow: flow} do
      {:ok, exec} = FlowExecutions.create_execution(flow)

      assert {:ok, failed} = FlowExecutions.fail_execution(exec, "timeout reached")
      assert failed.status == "failed"
      assert failed.error == "timeout reached"
      assert failed.duration_ms >= 0
      assert %DateTime{} = failed.finished_at
    end
  end

  describe "start_node_execution/3" do
    test "records a node that runs", %{flow: flow} do
      {:ok, exec} = FlowExecutions.create_execution(flow)

      assert %NodeExecution{node_id: "n1", node_type: "http_request", status: "running"} =
               FlowExecutions.start_node_execution(exec.id, "n1", :http_request)
    end

    test "uses the same record when the node starts again", %{flow: flow} do
      {:ok, exec} = FlowExecutions.create_execution(flow)
      first = FlowExecutions.start_node_execution(exec.id, "n1", :delay)
      assert FlowExecutions.start_node_execution(exec.id, "n1", :delay).id == first.id
    end
  end

  describe "complete_node_execution/3" do
    test "marks node as completed", %{flow: flow} do
      {:ok, exec} = FlowExecutions.create_execution(flow)

      node_exec = FlowExecutions.start_node_execution(exec.id, "n1", :http_request)

      output = %{"body" => "ok"}
      assert {:ok, completed} = FlowExecutions.complete_node_execution(node_exec, output, 42)
      assert completed.status == "completed"
      assert completed.output == output
      assert completed.duration_ms == 42
      assert %DateTime{} = completed.finished_at
    end
  end

  describe "fail_node_execution/2" do
    test "marks node as failed", %{flow: flow} do
      {:ok, exec} = FlowExecutions.create_execution(flow)

      node_exec = FlowExecutions.start_node_execution(exec.id, "n1", :http_request)

      assert {:ok, failed} = FlowExecutions.fail_node_execution(node_exec, "connection refused")
      assert failed.status == "failed"
      assert failed.error == "connection refused"
      assert failed.duration_ms >= 0
      assert %DateTime{} = failed.finished_at
    end
  end

  describe "merge_shared_state/2" do
    test "merges into empty shared_state", %{flow: flow} do
      {:ok, exec} = FlowExecutions.create_execution(flow)
      assert exec.shared_state == %{}

      assert :ok = FlowExecutions.merge_shared_state(exec.id, %{"key" => "value"})

      updated = FlowExecutions.get_execution(exec.id)
      assert updated.shared_state == %{"key" => "value"}
    end

    test "merges into existing shared_state preserving old keys", %{flow: flow} do
      {:ok, exec} = FlowExecutions.create_execution(flow)
      FlowExecutions.merge_shared_state(exec.id, %{"existing" => 1})

      assert :ok = FlowExecutions.merge_shared_state(exec.id, %{"new_key" => 2})

      updated = FlowExecutions.get_execution(exec.id)
      assert updated.shared_state == %{"existing" => 1, "new_key" => 2}
    end

    test "overlapping keys: new values win", %{flow: flow} do
      {:ok, exec} = FlowExecutions.create_execution(flow)
      FlowExecutions.merge_shared_state(exec.id, %{"key" => "original"})

      assert :ok = FlowExecutions.merge_shared_state(exec.id, %{"key" => "updated"})

      updated = FlowExecutions.get_execution(exec.id)
      assert updated.shared_state["key"] == "updated"
    end

    test "concurrent merges of different keys do not lose data", %{flow: flow} do
      {:ok, exec} = FlowExecutions.create_execution(flow)

      task1 = Task.async(fn -> FlowExecutions.merge_shared_state(exec.id, %{"a" => 1}) end)
      task2 = Task.async(fn -> FlowExecutions.merge_shared_state(exec.id, %{"b" => 2}) end)

      Task.await(task1)
      Task.await(task2)

      updated = FlowExecutions.get_execution(exec.id)
      assert updated.shared_state["a"] == 1
      assert updated.shared_state["b"] == 2
    end

    test "returns :ok for non-existent execution_id" do
      assert :ok = FlowExecutions.merge_shared_state(Ecto.UUID.generate(), %{"x" => 1})
    end
  end

  describe "fixtures" do
    test "flow_execution_fixture creates a valid execution" do
      exec = flow_execution_fixture()
      assert exec.id
      assert exec.flow_id
      assert exec.status == "pending"
    end

    test "node_execution_fixture creates a valid node execution" do
      node_exec = node_execution_fixture()
      assert node_exec.id
      assert node_exec.node_id == "n1"
      assert node_exec.node_type == "http_request"
    end
  end

  describe "files" do
    test "the ones of the input and of the results stay with the execution", %{flow: flow} do
      project = Repo.get!(Project, flow.project_id)

      [one, two] =
        for name <- ["a.txt", "b.txt"], do: file_fixture(%{project: project, name: name})

      input = %{"doc" => %{Files.reference(one) | "type" => "image/png"}}
      {:ok, execution} = FlowExecutions.create_execution(flow, input)
      assert execution.input["doc"]["type"] == "text/plain"
      assert %{executions: [%{id: id}]} = Files.uses(one)
      assert id == execution.id

      node = FlowExecutions.start_node_execution(execution.id, "n1", "http_request")

      {:ok, _node} =
        FlowExecutions.complete_node_execution(node, %{"body" => Files.reference(two)}, 1)

      assert %{executions: [%{id: ^id}]} = Files.uses(two)
    end
  end
end
