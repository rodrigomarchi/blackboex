defmodule BlackboexWeb.PublicApprovalLiveTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias Blackboex.Approvals
  alias Blackboex.Audit
  alias Blackboex.FlowExecutions
  alias Blackboex.Repo

  setup [:create_user_and_org]

  setup %{user: user, org: org} do
    sender = flow_fixture(%{user: user, org: org})
    set_definition!(sender, linear_definition([]))

    approval =
      approval_fixture(%{
        user: user,
        org: org,
        name: "Internal name",
        title: "Quote for {{input.name}}",
        message: "Total: **90**\nSee https://example.com/terms\n<script>bad()</script>",
        input: %{"name" => "Ana", "margin" => "secret margin"},
        link_flow_id: sender.id
      })

    %{approval: approval, path: ~p"/a/#{approval.token}"}
  end

  defp answer(view, decision, answer) do
    view
    |> form("#public-approval", %{"answer" => answer})
    |> render_submit(%{"decision" => decision})
  end

  test "shows what the step says, and nothing else of the flow", ctx do
    {:ok, view, html} = live(ctx.conn, ctx.path)
    assert html =~ "Quote for Ana"
    assert html =~ ctx.org.name
    assert html =~ "<strong>90</strong>"
    assert html =~ ~s(href="https://example.com/terms")
    assert html =~ "This page closes in"
    refute html =~ "<script>bad()"
    refute html =~ "secret margin"
    refute html =~ "Internal name"
    refute html =~ ctx.user.email
    # Enter in a field must not decide
    assert_has(view, "#public-approval > button[disabled]:first-of-type")
  end

  test "to open it decides nothing", ctx do
    assert ctx.conn |> get(ctx.path) |> html_response(200)
    assert Repo.reload!(ctx.approval).status == "pending"
  end

  test "takes one decision, with the name of the person", ctx do
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    {:ok, other, _html} = live(ctx.conn, ctx.path)

    assert answer(view, "approved", %{"decided_by_name" => "", "note" => "ok"}) =~ "Is required"
    assert Repo.reload!(ctx.approval).status == "pending"

    html = answer(view, "approved", %{"decided_by_name" => "Ana Lima", "note" => "Good price"})
    assert html =~ "Approved"
    assert html =~ "By Ana Lima."
    refute_has(view, "#public-approval")

    # The page that somebody else has open
    assert render(other) =~ "By Ana Lima."

    assert render_submit(other, "decide", %{
             "decision" => "rejected",
             "answer" => %{"decided_by_name" => "Eva"}
           }) =~ "By Ana Lima."

    assert FlowExecutions.get_execution(ctx.approval.flow_execution_id).status == "running"
    assert [log] = Enum.filter(Audit.list(ctx.org.id), &(&1.action == "approval.approved"))
    assert Audit.person(log) == "Someone without an account"
    assert log.detail == "Ana Lima, with the link"
  end

  test "a person can reject", ctx do
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    html = answer(view, "rejected", %{"decided_by_name" => "Ana", "note" => "Too much"})
    assert html =~ "Rejected"
    assert html =~ "Too much"
  end

  test "something that is not a decision changes nothing", ctx do
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    params = %{"decision" => "cancelled", "answer" => %{"decided_by_name" => "Ana"}}
    render_submit(view, "decide", params)
    assert Repo.reload!(ctx.approval).status == "pending"
  end

  test "says when the time ended, also with the page open", ctx do
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    past = DateTime.add(DateTime.utc_now(), -1, :second)
    ctx.approval |> Ecto.Changeset.change(expires_at: past) |> Repo.update!()

    send(view.pid, :tick)
    assert render(view) =~ "The time to decide ended"
    refute_has(view, "#public-approval")
  end

  test "says when the team decided, without who, or when the flow ended", ctx do
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    {:ok, _approval} = Approvals.decide(ctx.approval, ctx.user, :rejected)
    html = render(view)
    assert html =~ "Rejected"
    refute html =~ ctx.user.email

    ctx.approval |> Ecto.Changeset.change(status: "cancelled") |> Repo.update!()
    {:ok, _view, html} = live(ctx.conn, ctx.path)
    assert html =~ "A decision is no longer needed"
  end

  test "an address that does not exist", %{conn: conn} do
    {:ok, _view, html} = live(conn, ~p"/a/nothing")
    assert html =~ "There is nothing here"
  end

  test "the team sees the link, and who decided with it", ctx do
    conn = log_in_user(ctx.conn, ctx.user)
    project = Blackboex.Projects.get_project(ctx.org.id, ctx.approval.project_id)
    {:ok, view, _html} = live(conn, "/orgs/#{ctx.org.slug}/projects/#{project.slug}/approvals")
    assert_has(view, "[data-role=approval-link]", ctx.path)

    attrs = %{"decided_by_name" => "Ana Lima"}
    {:ok, _approval} = Approvals.decide(ctx.approval, :visitor, :approved, attrs)
    assert_has(view, "[data-role=closed-approval]", "Approved by Ana Lima")
    refute_has(view, "[data-role=approval-link]")
  end
end
