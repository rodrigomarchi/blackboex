defmodule Blackboex.UsageTest do
  @moduledoc "How much the flows and the APIs of some projects worked."
  use Blackboex.DataCase, async: true

  alias Blackboex.Apis.InvocationLog
  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutions.FlowExecution
  alias Blackboex.Repo
  alias Blackboex.Usage

  @moduletag :integration

  setup [:create_user_and_org, :create_project]

  setup ctx do
    attrs = Map.take(ctx, [:user, :org, :project])
    other = project_fixture(%{user: ctx.user, org: ctx.org})
    %{attrs: attrs, elsewhere: %{attrs | project: other}}
  end

  defp run(flow, status, ms, hours_ago \\ 0) do
    at = DateTime.add(DateTime.utc_now(), -hours_ago, :hour)

    %{flow: flow}
    |> flow_execution_fixture()
    |> change(status: status, duration_ms: ms, inserted_at: at)
    |> Repo.update!()
  end

  defp call(api, status, ms, hours_ago \\ 0) do
    log = invocation_log_fixture(%{api_id: api.id, status_code: status, duration_ms: ms})
    at = DateTime.add(DateTime.utc_now(), -hours_ago, :hour)
    Repo.update_all(from(l in InvocationLog, where: l.id == ^log.id), set: [inserted_at: at])
  end

  test "nothing ran: zeros, and every hour is there", ctx do
    for report <- [Usage.flows([ctx.project.id], :day), Usage.apis([ctx.project.id], :day)] do
      assert %{total: 0, failed: 0, average_ms: nil, slow_ms: nil, top: []} = report
      assert length(report.moments) == 24
      assert Enum.all?(report.moments, &(&1.total == 0 and &1.failed == 0))
    end

    assert %{total: 0} = Usage.flows([], :week)
  end

  test "the runs of the flows of these projects, and of no other", ctx do
    flow = flow_fixture(Map.put(ctx.attrs, :name, "Invoices"))
    other = flow_fixture(Map.put(ctx.elsewhere, :name, "Other"))
    run(flow, "completed", 100)
    run(flow, "failed", 300)
    run(flow, "halted", nil)
    run(other, "completed", 1000)

    report = Usage.flows([ctx.project.id], :day)
    assert %{total: 3, failed: 1, average_ms: 200.0} = report
    assert_in_delta report.slow_ms, 290.0, 0.1
    assert %{total: 3, failed: 1} = List.last(report.moments)
    assert [%{name: "Invoices", total: 3, failed: 1, average_ms: 200.0} = top] = report.top
    assert {top.id, top.slug, top.project_id} == {flow.id, flow.slug, ctx.project.id}

    both = Usage.flows([ctx.project.id, ctx.elsewhere.project.id], :day)
    assert Enum.map(both.top, & &1.name) == ["Invoices", "Other"]
  end

  test "a run that waited counts, but the time it waited does not", ctx do
    flow = flow_fixture(ctx.attrs)
    run(flow, "completed", 100)
    hour = 3_600_000

    for wait <- [%{event_type: "payment"}, %{waits_on: [Ecto.UUID.generate()]}] do
      waited = run(flow, "completed", hour)
      step = node_execution_fixture(%{flow_execution: waited, node_type: "approval"})
      {:ok, _step} = FlowExecutions.halt_node_execution(step, wait, %{})
    end

    report = Usage.flows([ctx.project.id], :day)
    assert %{total: 3, waited: 2, average_ms: 100.0, slow_ms: 100.0} = report
    assert [%{total: 3, average_ms: 100.0}] = report.top
  end

  test "the tests of a flow do not count", ctx do
    flow = flow_fixture(ctx.attrs)
    run(flow, "completed", 10)
    Repo.update_all(FlowExecution, set: [kind: "test"])
    assert %{total: 0} = Usage.flows([ctx.project.id], :month)
  end

  test "the calls of the APIs, where an answer of 400 or more failed", ctx do
    api = api_fixture(ctx.attrs)
    for status <- [200, 302, 404, 500], do: call(api, status, 50)

    assert %{total: 4, failed: 2, average_ms: 50.0, top: [%{total: 4, failed: 2}]} =
             Usage.apis([ctx.project.id], :week)
  end

  test "each period has its days", ctx do
    flow = flow_fixture(ctx.attrs)
    run(flow, "completed", 1)
    run(flow, "completed", 1, 3 * 24)
    run(flow, "completed", 1, 20 * 24)
    run(flow, "completed", 1, 40 * 24)

    for {period, total, moments} <- [{:day, 1, 24}, {:week, 2, 7}, {:month, 3, 30}] do
      report = Usage.flows([ctx.project.id], period)
      assert {period, report.total, length(report.moments)} == {period, total, moments}
      assert Enum.sum_by(report.moments, & &1.total) == total
    end
  end

  test "the 10 that worked the most, in order", ctx do
    for times <- 1..12 do
      api = api_fixture(Map.put(ctx.attrs, :name, "API #{times}"))
      for _call <- 1..times, do: call(api, 200, 1)
    end

    top = Usage.apis([ctx.project.id], :day).top
    assert Enum.map(top, & &1.total) == Enum.to_list(12..3//-1)
    assert hd(top).name == "API 12"
  end

  test "the last days of each API, also of one that nobody calls", ctx do
    api = api_fixture(ctx.attrs)
    quiet = api_fixture(ctx.attrs)
    call(api, 200, 100)
    call(api, 500, 300)
    call(api, 200, 200, 2 * 24)
    call(api, 200, 200, 9 * 24)

    use = Usage.of_apis([api, quiet], 7)
    assert use[api.id] == %{days: [0, 0, 0, 0, 1, 0, 2], total: 3, errors: 1, latency: 200.0}
    assert use[quiet.id] == %{days: List.duplicate(0, 7), total: 0, errors: 0, latency: nil}
  end
end
