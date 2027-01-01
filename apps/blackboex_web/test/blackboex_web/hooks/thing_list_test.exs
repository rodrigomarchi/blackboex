defmodule BlackboexWeb.Hooks.ThingListTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias Blackboex.Projects
  alias Blackboex.Tables

  setup [:register_and_log_in_user, :create_org, :create_project]

  # Any kind of thing works in the same way: these are tables
  setup ctx, do: %{path: "/orgs/#{ctx.org.slug}/projects/#{ctx.project.slug}/tables"}

  defp names(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("[data-role=thing-card] a.block")
    |> Enum.map(&(&1 |> LazyHTML.text() |> String.trim()))
  end

  defp tables(ctx, names),
    do: for(name <- names, do: table_fixture(%{project: ctx.project, name: name}))

  defp ask(view, verb, thing) do
    view |> element("[phx-value-verb=#{verb}][phx-value-id='#{thing.id}']") |> render_click()
  end

  test "searches and orders, and the address keeps both", ctx do
    tables(ctx, ["Banana", "apple", "Cherry"])
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    assert names(view) == ["Cherry", "apple", "Banana"]

    view |> form("#list-view", q: "", sort: "name") |> render_change()
    assert_patch(view, ctx.path <> "?sort=name")
    assert names(view) == ["apple", "Banana", "Cherry"]

    view |> form("#list-view", q: " AN ", sort: "name") |> render_change()
    assert_patch(view, ctx.path <> "?q=AN&sort=name")
    assert names(view) == ["Banana"]

    assert view |> form("#list-view", q: "nothing") |> render_change() =~ "Nothing matches"
    view |> element("a", "See all") |> render_click()
    assert length(names(view)) == 3
  end

  test "has pages, and a wrong address is the first one", ctx do
    tables(ctx, for(n <- 10..34, do: "Table #{n}"))
    {:ok, view, _html} = live(ctx.conn, ctx.path <> "?sort=name")
    assert length(names(view)) == 24

    view |> element("a", "Next") |> render_click()
    assert_patch(view, ctx.path <> "?sort=name&page=2")
    assert names(view) == ["Table 34"]

    {:ok, view, _html} = live(ctx.conn, ctx.path <> "?sort=wrong&page=x&show=y&q[]=1")
    assert length(names(view)) == 24
    {:ok, view, _html} = live(ctx.conn, ctx.path <> "?page=99")
    assert length(names(view)) == 1
  end

  test "renames a thing, and says what is wrong with a name", ctx do
    [table, _other] = tables(ctx, ["People", "Orders"])
    {:ok, view, _html} = live(ctx.conn, ctx.path)

    assert ask(view, "rename", table) =~ "Rename this table"
    assert view |> form("#list-rename", name: " ") |> render_submit() =~ "can&#39;t be blank"

    long = String.duplicate("a", 81)
    assert view |> form("#list-rename", name: long) |> render_submit() =~ "at most 80 characters"

    assert view |> form("#list-rename", name: "Clients") |> render_submit() =~
             "People is now Clients."

    assert Tables.get(ctx.project.id, table.id).name == "Clients"
    refute_has(view, "#list-rename")
  end

  test "deletes only after asking", ctx do
    [table] = tables(ctx, ["People"])
    {:ok, view, _html} = live(ctx.conn, ctx.path)

    # Without a question, there is nothing to delete
    render_hook(view, "list:delete", %{id: table.id})
    assert Tables.get(ctx.project.id, table.id)

    ask(view, "delete", table)
    render_hook(view, "dismiss_confirm")
    refute_has(view, "#confirm-dialog-accept")

    ask(view, "delete", table)
    assert view |> element("#confirm-dialog-accept") |> render_click() =~ "People deleted."
    assert_has(view, "[data-role=start-points]")
  end

  test "says when somebody else deleted the thing", ctx do
    [table] = tables(ctx, ["People"])
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    {:ok, _table} = Tables.delete(table)
    assert ask(view, "rename", table) =~ "It is not here any more."
  end

  test "shows what other people do", ctx do
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    tables(ctx, ["From a flow"])
    send(view.pid, :refresh_list)
    assert names(view) == ["From a flow"]
  end

  describe "the roles" do
    setup ctx do
      member = user_fixture()
      org_member_fixture(%{org: ctx.org, user: member, role: :member})
      project = %{project: ctx.project, user: member, role: :viewer}
      %{conn: log_in_user(ctx.conn, member), membership: project_membership_fixture(project)}
    end

    test "who only reads sees no buttons, and cannot send their events", ctx do
      {:ok, view, html} = live(ctx.conn, ctx.path)
      assert html =~ "No tables yet"
      refute_has(view, "[data-role=start-points]")

      [table] = tables(ctx, ["People"])
      {:ok, view, _html} = live(ctx.conn, ctx.path)
      refute_has(view, "[data-testid=list-new]")
      refute_has(view, "[phx-value-verb]")

      for {verb, event} <- [{"rename", "list:rename"}, {"delete", "list:delete"}] do
        render_hook(view, "list:ask", %{verb: verb, id: table.id})
        assert render_hook(view, event, %{name: "Other"}) =~ "Not authorized."
      end

      assert Tables.get(ctx.project.id, table.id).name == "People"
    end

    test "a role that changed applies to a page that is open", ctx do
      [table] = tables(ctx, ["People"])
      {:ok, membership} = Projects.update_project_member_role(ctx.membership, :admin)
      {:ok, view, _html} = live(ctx.conn, ctx.path)
      ask(view, "delete", table)

      {:ok, _membership} = Projects.update_project_member_role(membership, :editor)
      assert view |> element("#confirm-dialog-accept") |> render_click() =~ "Not authorized."
      assert Tables.get(ctx.project.id, table.id)
    end
  end
end
