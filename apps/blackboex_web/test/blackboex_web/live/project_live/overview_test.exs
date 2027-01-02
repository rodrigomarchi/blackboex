defmodule BlackboexWeb.ProjectLive.OverviewTest do
  use BlackboexWeb.ConnCase, async: true

  alias Blackboex.FlowExecutions
  alias Blackboex.Projects

  @moduletag :liveview

  setup [:register_and_log_in_user, :create_org, :create_project]

  setup %{org: org, project: project},
    do: %{base: "/orgs/#{org.slug}/projects/#{project.slug}"}

  defp open(ctx) do
    {:ok, view, _html} = live(ctx.conn, ctx.base)
    view
  end

  defp flow(ctx, attrs \\ %{}) do
    flow_fixture(Map.merge(%{user: ctx.user, org: ctx.org, project: ctx.project}, attrs))
  end

  defp failed_run(flow) do
    {:ok, run} =
      flow_execution_fixture(%{flow: flow}) |> FlowExecutions.fail_execution("It broke")

    run
  end

  test "an empty project shows what can be made in it", ctx do
    view = open(ctx)
    assert_has(view, "[data-role=empty-project] a[href='#{ctx.base}/flows/new']")
    assert_has(view, "[data-role=empty-project] a[href='#{ctx.base}/chats/new']")
    refute_has(view, "[data-role=needs-you]")
  end

  test "who only looks does not see the ways to start", ctx do
    member =
      %{org: ctx.org, role: :member} |> org_member_fixture() |> Blackboex.Repo.preload(:user)

    project_membership_fixture(%{project: ctx.project, user: member.user, role: :viewer})
    view = open(%{ctx | conn: log_in_user(build_conn(), member.user)})
    assert_has(view, "[data-role=empty-project]")
    refute_has(view, "[data-role=empty-project] a")
  end

  test "says when nothing needs a person, and how many things there are", ctx do
    flow(ctx)
    view = open(ctx)
    assert_has(view, "[data-role=needs-you]", "Nobody waits for a decision")
    assert_has(view, "[data-role=inside][data-area=flows]", "1")
    refute_has(view, "[data-role=runs-next]")
  end

  test "the runs that failed open in the editor", ctx do
    flow = flow(ctx, %{name: "Send report"})
    run = failed_run(flow)
    view = open(ctx)

    path = "#{ctx.base}/flows/#{flow.id}/edit?execution=#{run.id}"
    assert_has(view, "[data-role=failed] a[href='#{path}']", "Send report")
    assert_has(view, "[data-role=week]", "1 failed")
  end

  test "a flow that took down the flow that called it is one failure", ctx do
    outer = failed_run(flow(ctx, %{name: "Close the month"}))
    inner = failed_run(flow(ctx, %{name: "Send report"}))
    origin = [parent_execution_id: outer.id, parent_node_id: "n2"]
    inner |> Ecto.Changeset.change(origin) |> Blackboex.Repo.update!()

    view = open(ctx)
    assert_has(view, "[data-role=failed]", "Close the month")
    refute_has(view, "[data-role=failed]", "Send report")
    assert Blackboex.Projects.contents([ctx.project])[ctx.project.id][:failed] == 1

    # Who called went on without it, so this is the only place that says it
    outer |> Ecto.Changeset.change(status: "completed") |> Blackboex.Repo.update!()
    assert_has(open(ctx), "[data-role=failed]", "Send report")
  end

  test "a new approval appears by itself, also in the menu", ctx do
    flow(ctx)
    view = open(ctx)
    refute_has(view, "#app-sidebar-desktop [data-role=sidebar-count]")

    approval = approval_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project})
    assert_has(view, "[data-role=waiting]", approval.title)
    assert_has(view, "#app-sidebar-desktop [data-role=sidebar-count]", "1")
  end

  test "what runs next, without the schedules that are paused", ctx do
    attrs = %{user: ctx.user, org: ctx.org, project: ctx.project, name: "Every day"}
    live = active_flow_fixture(attrs)
    flow_schedule_fixture(%{flow: live})
    paused = flow(ctx, %{name: "Stopped"})
    flow_schedule_fixture(%{flow: paused})

    view = open(ctx)
    assert_has(view, "[data-role=next]", "Every day")
    refute_has(view, "[data-role=next]", "Stopped")
  end

  test "what AI cost in the month, against the limit", ctx do
    flow(ctx)
    {:ok, _project} = Projects.update_project(ctx.project, %{ai_limit_micros: "10"})

    llm_usage_fixture(%{
      organization_id: ctx.org.id,
      project_id: ctx.project.id,
      cost_micros: 2_500_000
    })

    view = open(ctx)
    assert_has(view, "[data-role=month-spending]", "$2.50")
    assert_has(view, "[data-role=month-spending] [data-level=ok]", "25%")
  end

  test "does not have what is in another project", ctx do
    other = project_fixture(%{user: ctx.user, org: ctx.org, name: "Other"})
    flow = flow(%{ctx | project: other}, %{name: "Hidden"})
    failed_run(flow)
    assert_has(open(ctx), "[data-role=empty-project]")
  end
end
