defmodule BlackboexWeb.StartLiveTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias Blackboex.Interfaces
  alias Blackboex.Projects
  alias BlackboexWeb.Areas
  alias BlackboexWeb.Starters

  setup [:register_and_log_in_user, :create_org, :create_project]
  setup ctx, do: %{base: "/orgs/#{ctx.org.slug}/projects/#{ctx.project.slug}"}

  @kinds [:forms, :chats, :tables, :knowledge]

  test "every way to start of every kind has its screen", ctx do
    for kind <- @kinds do
      path = ctx.base <> Areas.get(kind).path <> "/new"
      {:ok, view, html} = live(ctx.conn, path)
      assert html =~ Starters.about(kind).lead

      for starter <- Starters.all(kind) do
        assert_has(view, "a[href='#{path}/#{starter.id}']")
        assert {:ok, _view, _html} = live(ctx.conn, "#{path}/#{starter.id}")
      end
    end
  end

  test "the thing has the name that the person wrote", ctx do
    {:ok, view, html} = live(ctx.conn, ctx.base <> "/forms/new/event")
    assert html =~ "A flow that runs with each answer"

    {:ok, _view, html} =
      view
      |> form("#start-form", name: " Summer party ")
      |> render_submit()
      |> follow_redirect(ctx.conn)

    assert html =~ "Summer party"

    assert [%{title: "Summer party", flow: %{name: "Summer party"}}] =
             Interfaces.list(ctx.project.id, "form")
  end

  test "says what is wrong with a name", ctx do
    {:ok, view, _html} = live(ctx.conn, ctx.base <> "/forms/new/event")
    assert view |> form("#start-form", name: " ") |> render_submit() =~ "can&#39;t be blank"
    assert Interfaces.list(ctx.project.id, "form") == []
  end

  test "goes back to the list from a way to start that does not exist", ctx do
    assert {:error, {:live_redirect, %{to: to}}} =
             live(ctx.conn, ctx.base <> "/chats/new/nothing")

    assert to == ctx.base <> "/chats"
  end

  test "only who can create starts a thing", ctx do
    member = user_fixture()
    org_member_fixture(%{org: ctx.org, user: member, role: :member})
    attrs = %{project: ctx.project, user: member, role: :editor}
    membership = project_membership_fixture(attrs)
    conn = log_in_user(ctx.conn, member)
    flow = flow_fixture(Map.take(ctx, [:user, :org, :project]))

    {:ok, start, _html} = live(conn, ctx.base <> "/forms/new")
    {:ok, name, _html} = live(conn, ctx.base <> "/forms/new/event")
    {:ok, _membership} = Projects.update_project_member_role(membership, :viewer)

    assert render_hook(start, "pick_flow", %{id: flow.id}) =~ "Not authorized."
    assert name |> form("#start-form", name: "Mine") |> render_submit() =~ "Not authorized."
    assert Interfaces.list(ctx.project.id, "form") == []

    for kind <- @kinds do
      path = ctx.base <> Areas.get(kind).path
      assert {:error, {:live_redirect, %{to: ^path}}} = live(conn, path <> "/new")
    end
  end
end
