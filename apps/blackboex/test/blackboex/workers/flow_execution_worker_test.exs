defmodule Blackboex.Workers.FlowExecutionWorkerTest do
  use Blackboex.DataCase, async: true
  use Oban.Testing, repo: Blackboex.Repo

  @moduletag :integration

  alias Blackboex.FlowExecutions
  alias Blackboex.Workers.FlowExecutionWorker

  setup [:create_user_and_org, :create_flow]

  defp create_execution(flow, steps) do
    flow = set_definition!(flow, linear_definition(steps))
    {:ok, execution} = FlowExecutions.create_execution(flow, %{"n" => 1})
    {%{execution_id: execution.id, flow_id: flow.id}, execution.id}
  end

  test "saves the output of the flow", %{flow: flow} do
    {args, id} = create_execution(flow, [{"elixir_code", %{"code" => ~s|input["n"] + 1|}}])

    assert :ok = perform_job(FlowExecutionWorker, args)

    execution = FlowExecutions.get_execution(id)
    assert execution.status == "completed"
    assert execution.output == %{"value" => 2}
  end

  test "stops at a node that waits for a webhook, and does not start again", %{flow: flow} do
    {args, id} = create_execution(flow, [{"webhook_wait", %{"event_type" => "approved"}}])

    assert :ok = perform_job(FlowExecutionWorker, args)
    execution = FlowExecutions.get_execution(id)
    assert execution.status == "halted"

    assert :ok = perform_job(FlowExecutionWorker, args)
    again = FlowExecutions.get_execution(id)
    assert again.status == "halted"
    assert again.node_executions == execution.node_executions
  end

  @tag :capture_log
  test "saves why the flow failed", %{flow: flow} do
    {args, id} = create_execution(flow, [{"elixir_code", %{"code" => ~s|raise "no stock"|}}])

    assert {:error, message} = perform_job(FlowExecutionWorker, args)
    assert message =~ "no stock"

    execution = FlowExecutions.get_execution(id)
    assert execution.status == "failed"
    assert execution.error == message
  end
end
