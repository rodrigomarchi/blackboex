defmodule BlackboexWeb.UsageLive.WorkTest do
  use BlackboexWeb.ConnCase, async: true

  alias Blackboex.FlowExecutions

  @moduletag :liveview

  setup [:register_and_log_in_user, :create_org, :create_project]

  setup %{org: org, project: project, user: user} do
    flow = flow_fixture(%{user: user, org: org, project: project, name: "Send report"})
    api = api_fixture(%{user: user, org: org, project: project, name: "Tax"})
    org_path = "/orgs/#{org.slug}"
    base = "#{org_path}/projects/#{project.slug}"
    %{flow: flow, api: api, org_path: org_path, base: base}
  end

  defp open(conn, path) do
    {:ok, view, _html} = live(conn, path)
    view
  end

  test "the runs of the flows, with the ones that failed", ctx do
    flow_execution_fixture(%{flow: ctx.flow})
    run = flow_execution_fixture(%{flow: ctx.flow})
    {:ok, _run} = FlowExecutions.fail_execution(run, "It broke")
    view = open(ctx.conn, "#{ctx.base}/usage")

    assert_has(view, "#usage-top a[href='#{ctx.base}/flows/#{ctx.flow.id}/edit']", "Send report")
    assert_has(view, "#usage-top", "2 runs")
    assert_has(view, "#usage-top", "1 failed (50%)")
  end

  test "says that the times do not include the runs that waited", ctx do
    run = flow_execution_fixture(%{flow: ctx.flow})
    refute_has(open(ctx.conn, "#{ctx.base}/usage"), "[data-role=waited]")

    step = node_execution_fixture(%{flow_execution: run, node_type: "webhook_wait"})
    {:ok, _step} = FlowExecutions.halt_node_execution(step, %{event_type: "payment"}, %{})
    assert_has(open(ctx.conn, "#{ctx.base}/usage"), "[data-role=waited]", "1 run waited")
  end

  test "the calls of the APIs", ctx do
    invocation_log_fixture(%{api_id: ctx.api.id, status_code: 200, duration_ms: 42})
    view = open(ctx.conn, "#{ctx.base}/usage/apis")

    assert_has(
      view,
      "#usage-top a[href='#{ctx.base}/apis/#{ctx.api.slug}/edit/metrics']",
      "Tax"
    )

    assert_has(view, "#usage-top", "none failed · 42ms on average")
  end

  test "says when nothing ran, and another period is one click away", ctx do
    days = DateTime.add(DateTime.utc_now(), -3, :day)
    invocation_log_fixture(%{api_id: ctx.api.id, inserted_at: days})
    view = open(ctx.conn, "#{ctx.base}/usage/apis?period=24h")
    assert render(view) =~ "No call in this time"

    view |> element("a", "7 days") |> render_click()
    assert_has(view, "#usage-top", "1 call")
    assert_has(view, "a[aria-current=true]", "7 days")
  end

  test "a wrong period is the last 7 days", ctx do
    for period <- ["period=x", "period[]=1"] do
      view = open(ctx.conn, "#{ctx.base}/usage?#{period}")
      assert_has(view, "a[aria-current=true]", "7 days")
    end
  end

  test "an organization has only the projects that the person can enter", ctx do
    member =
      %{org: ctx.org, role: :member} |> org_member_fixture() |> Blackboex.Repo.preload(:user)

    project_membership_fixture(%{project: ctx.project, user: member.user, role: :viewer})
    secret = project_fixture(%{user: ctx.user, org: ctx.org, name: "Secret"})
    hidden = api_fixture(%{user: ctx.user, org: ctx.org, project: secret, name: "Hidden"})
    for api <- [ctx.api, hidden], do: invocation_log_fixture(%{api_id: api.id})

    view = open(ctx.conn, "#{ctx.org_path}/usage/apis")
    assert_has(view, "#usage-top", "Hidden")
    assert_has(view, "#usage-top", "Secret")

    view = open(log_in_user(build_conn(), member.user), "#{ctx.org_path}/usage/apis")
    assert_has(view, "#usage-top", "Tax")
    refute_has(view, "#usage-top", "Hidden")
  end

  test "an organization has no limit to change", ctx do
    view = open(ctx.conn, "#{ctx.org_path}/usage/spending")
    assert render_click(view, "edit_limit", %{"scope" => "project"}) =~ "only inside a project"
  end
end
