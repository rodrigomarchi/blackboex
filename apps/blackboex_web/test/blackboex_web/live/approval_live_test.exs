defmodule BlackboexWeb.ApprovalLiveTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias Blackboex.Approvals
  alias Blackboex.FlowExecutions
  alias Blackboex.Repo

  setup [:register_and_log_in_user, :create_org]

  setup %{org: org, project: project} do
    base = "/orgs/#{org.slug}/projects/#{project.slug}"
    %{base: base, path: base <> "/approvals"}
  end

  defp ask(ctx, attrs \\ %{}) do
    approval_fixture(Map.merge(%{user: ctx.user, org: ctx.org, project: ctx.project}, attrs))
  end

  defp decide(view, approval, decision, note \\ "") do
    view
    |> form("#approval-#{approval.id}", %{"note" => note})
    |> render_submit(%{"decision" => decision})
  end

  test "says that nothing waits", ctx do
    {:ok, view, html} = live(ctx.conn, ctx.path)
    assert html =~ "Nothing waits for you"
    assert_has(view, "a[href='#{ctx.base}/flows']")
    refute_has(view, "[data-role=sidebar-count]")
  end

  test "shows what a flow asks, with its data", ctx do
    approval =
      ask(ctx, %{
        name: "Refunds",
        title: "Refund {{input.name}}?",
        message: "Order 12",
        expires_in_hours: 2,
        input: %{"name" => "Ana", "total_value" => 90, "items" => [1]}
      })

    {:ok, view, _html} = live(ctx.conn, ctx.path)
    card = view |> element("[data-role=approval]") |> render()
    assert card =~ "Refund Ana?"
    assert card =~ ">Order 12<"
    assert card =~ "Total value"
    assert card =~ "Expires in"
    path = "#{ctx.base}/flows/#{approval.flow_execution.flow_id}/edit"
    assert_has(view, "a[href='#{path}?execution=#{approval.flow_execution_id}']", "Refunds")
  end

  test "shows only what people wrote in a row of a table", ctx do
    table = table_fixture(%{project: ctx.project, columns: [%{name: "name", type: "text"}]})
    row = table |> row_fixture(%{"name" => "Ana"}) |> Blackboex.Tables.row_map()
    ask(ctx, %{input: row})

    {:ok, view, _html} = live(ctx.conn, ctx.path)
    card = view |> element("[data-role=approval]") |> render()
    assert card =~ "Ana"
    refute card =~ row["id"]
    refute card =~ "Inserted at"
  end

  test "approves with a note, and the flow continues", ctx do
    approval = ask(ctx)
    {:ok, view, _html} = live(ctx.conn, ctx.path)

    assert decide(view, approval, "approved", "go ahead") =~ "Approved: Approval"
    refute_has(view, "[data-role=approval]")
    closed = view |> element("[data-role=closed-approval][data-status=approved]") |> render()
    assert closed =~ "go ahead"
    assert closed =~ ctx.user.email
    assert FlowExecutions.get_execution(approval.flow_execution_id).status == "running"
  end

  test "rejects", ctx do
    approval = ask(ctx)
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    decide(view, approval, "rejected")
    assert_has(view, "[data-role=closed-approval][data-status=rejected]")
  end

  test "someone else decided first", ctx do
    approval = ask(ctx)
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    closed = %{status: "rejected", decided_at: DateTime.utc_now()}
    Repo.update!(Ecto.Changeset.change(approval, closed))
    assert decide(view, approval, "approved") =~ "already closed"
  end

  test "a new approval appears by itself, also in the sidebar, and keeps the note", ctx do
    first = ask(ctx)
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    {:ok, other_page, _html} = live(ctx.conn, ctx.base <> "/flows")

    view |> form("#approval-#{first.id}", %{"note" => "half"}) |> render_change()
    ask(ctx, %{title: "Second"})

    assert render(view) =~ "Second"
    assert view |> element("#approval-#{first.id} textarea") |> render() =~ "half"
    assert_has(view, "#app-sidebar-desktop [data-role=sidebar-count]", "2")
    render(other_page)
    assert_has(other_page, "#app-sidebar-desktop [data-role=sidebar-count]", "2")
  end

  test "an approval of another project cannot be decided here", ctx do
    foreign = approval_fixture()
    ask(ctx)
    {:ok, view, _html} = live(ctx.conn, ctx.path)

    html =
      render_submit(view, "decide", %{"approval_id" => foreign.id, "decision" => "approved"})

    assert html =~ "already closed"
    assert Repo.reload!(foreign).status == "pending"
    assert length(Approvals.list_pending(ctx.project.id)) == 1
  end

  test "who can only see the project does not decide", ctx do
    approval = ask(ctx)
    viewer = user_fixture()
    org_member_fixture(%{org: ctx.org, user: viewer, role: :member})
    project_membership_fixture(%{project: ctx.project, user: viewer, role: :viewer})
    {:ok, view, _html} = ctx.conn |> log_in_user(viewer) |> live(ctx.path)

    assert decide(view, approval, "approved") =~ "Not authorized."
    assert Repo.reload!(approval).status == "pending"
  end
end
