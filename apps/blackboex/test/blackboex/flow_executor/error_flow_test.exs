defmodule Blackboex.FlowExecutor.ErrorFlowTest do
  use Blackboex.DataCase, async: true

  @moduletag :integration

  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.Flows

  setup [:create_user_and_org, :create_flow]

  setup %{user: user, org: org} do
    %{error_flow: flow_fixture(%{user: user, org: org, name: "Alert"})}
  end

  defp fails!(flow, error_flow) do
    steps = [{"elixir_code", %{"name" => "Stop", "code" => ~s(raise "no stock")}}]
    {:ok, flow} = flow |> set_definition!(linear_definition(steps)) |> on_error(error_flow)
    flow
  end

  defp on_error(flow, error_flow), do: Flows.set_error_flow(flow, error_flow.id)

  defp run_jobs, do: Oban.drain_queue(queue: :flows, with_recursion: true)
  defp runs(flow), do: FlowExecutions.list_executions_for_flow(flow.id)

  test "runs with what failed", %{flow: flow, error_flow: error_flow} do
    set_definition!(error_flow, linear_definition())
    flow = fails!(flow, error_flow)

    assert {:error, %{execution_id: id}} = FlowExecutor.execute_sync(flow, %{"order" => 1})
    run_jobs()

    assert [%{status: "completed", failed_execution_id: ^id, input: input}] = runs(error_flow)

    assert %{
             "flow_id" => flow_id,
             "flow_name" => flow_name,
             "execution_id" => ^id,
             "error" => error,
             "node" => %{"id" => "n2", "name" => "Stop"},
             "input" => %{"order" => 1},
             "failed_at" => _
           } = input

    assert error =~ "no stock"
    assert {flow_id, flow_name} == {flow.id, flow.name}
  end

  test "does not run when the flow completes", %{flow: flow, error_flow: error_flow} do
    {:ok, flow} = flow |> set_definition!(linear_definition()) |> on_error(error_flow)

    assert {:ok, _} = FlowExecutor.execute_sync(flow, %{})
    assert runs(error_flow) == []
  end

  test "an error flow that fails does not start another", %{flow: flow, error_flow: error_flow} do
    flow = fails!(flow, error_flow)
    fails!(error_flow, flow)

    assert {:error, _} = FlowExecutor.execute_sync(flow, %{})
    run_jobs()
    assert [_execution] = runs(flow)
    assert [%{status: "failed"}] = runs(error_flow)
  end

  test "a sub-flow leaves it to the flow that called it", context do
    %{user: user, org: org, flow: flow, error_flow: error_flow} = context
    child = flow_fixture(%{user: user, org: org, name: "Child"})
    fails!(child, error_flow)

    steps = [{"sub_flow", %{"flow_id" => child.id}}]
    {:ok, flow} = flow |> set_definition!(linear_definition(steps)) |> on_error(error_flow)

    assert {:error, %{execution_id: id}} = FlowExecutor.execute_sync(flow, %{})
    assert [%{failed_execution_id: ^id}] = runs(error_flow)
  end

  test "cannot be the flow itself or a flow of another organization", %{flow: flow} do
    assert {:error, :not_found} = on_error(flow, flow)
    assert {:error, :not_found} = on_error(flow, flow_fixture())
  end

  test "can be removed, also when it is deleted", %{flow: flow, error_flow: error_flow} do
    {:ok, flow} = on_error(flow, error_flow)
    assert {:ok, %{error_flow_id: nil}} = Flows.set_error_flow(flow, nil)

    {:ok, flow} = on_error(Repo.reload!(flow), error_flow)
    Flows.delete_flow(error_flow)
    assert Repo.reload!(flow).error_flow_id == nil
  end
end
