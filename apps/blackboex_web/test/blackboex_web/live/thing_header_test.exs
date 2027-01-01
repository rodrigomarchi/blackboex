defmodule BlackboexWeb.ThingHeaderTest do
  @moduledoc "The same header in the screen of each thing, and the search to go to another one."
  use BlackboexWeb.ConnCase, async: true

  alias BlackboexWeb.Areas
  alias BlackboexWeb.Components.Helpers
  alias BlackboexWeb.Things

  @moduletag :liveview

  @switch ~s([data-testid="thing-switch"])
  @list ~s([data-role="thing-switcher"] [data-role="switcher-list"])

  setup [:register_and_log_in_user, :create_org, :create_project]

  setup %{user: user, org: org, project: project} do
    attrs = %{user: user, org: org, project: project}
    %{attrs: attrs, base: "/orgs/#{org.slug}/projects/#{project.slug}"}
  end

  defp make(:flows, attrs, name), do: flow_fixture(Map.put(attrs, :name, name))
  defp make(:apis, attrs, name), do: api_fixture(Map.put(attrs, :name, name))
  defp make(:playgrounds, attrs, name), do: playground_fixture(Map.put(attrs, :name, name))
  defp make(:pages, attrs, name), do: page_fixture(Map.put(attrs, :title, name))
  defp make(:forms, attrs, name), do: form_fixture(Map.put(attrs, :title, name))
  defp make(:chats, attrs, name), do: chat_fixture(Map.put(attrs, :title, name))
  defp make(:tables, attrs, name), do: table_fixture(Map.put(attrs, :name, name))
  defp make(:knowledge, attrs, name), do: collection_fixture(Map.put(attrs, :name, name))

  for kind <- [:flows, :apis, :playgrounds, :pages, :forms, :chats, :tables, :knowledge] do
    test "#{kind}: back to the list, the name, and a way to another one", ctx do
      kind = unquote(kind)
      area = Areas.get(kind)
      list = ctx.base <> area.path
      first = make(kind, ctx.attrs, "First one")
      second = make(kind, ctx.attrs, "Second one")

      {:ok, view, _html} = live(ctx.conn, Things.path(kind, list, first))

      assert_has(view, ~s(header a[href="#{list}"][title="All #{Areas.many(area)}"]))
      assert view |> element("h1 #{@switch}") |> render() =~ "First one"
      refute_has(view, @list)

      view |> element(@switch) |> render_click()
      there = Things.path(kind, list, second)
      assert_has(view, ~s(#{@list} a[href="#{there}"]))
      assert_has(view, ~s(#{@list} a[aria-current="page"]), "First one")
      assert_has(view, ~s(#{@list} a[href="#{list}/new"]))

      view |> element("#thing-switcher-search") |> render_change(%{search: "FIRST"})
      refute_has(view, ~s(#{@list} a[href="#{there}"]))

      view |> element("#thing-switcher-search") |> render_change(%{search: "none"})
      assert view |> element(@list) |> render() =~ "Nothing matches"
      view |> element("#thing-switcher-search") |> render_submit(%{search: "none"})
      assert_has(view, @list)

      # Enter goes to the first one that matches
      view |> element("#thing-switcher-search") |> render_submit(%{search: " second "})
      assert_redirect(view, there)
    end
  end

  test "a second click closes the search", ctx do
    table = make(:tables, ctx.attrs, "Customers")
    {:ok, view, _html} = live(ctx.conn, "#{ctx.base}/tables/#{table.id}")

    view |> element(@switch) |> render_click()
    assert_has(view, @list)
    view |> element(@switch) |> render_click()
    refute_has(view, @list)
  end

  test "who only reads gets no way to make one", ctx do
    table = make(:tables, ctx.attrs, "Customers")
    reader = user_fixture()
    org_member_fixture(%{org: ctx.org, user: reader, role: :member})
    project_membership_fixture(%{project: ctx.project, user: reader, role: :viewer})

    {:ok, view, _html} =
      live(log_in_user(ctx.conn, reader), "#{ctx.base}/tables/#{table.id}")

    view |> element(@switch) |> render_click()
    assert_has(view, ~s(#{@list} a[href="#{ctx.base}/tables"]))
    refute_has(view, ~s(#{@list} a[href="#{ctx.base}/tables/new"]))
  end

  test "editors and lists are one session, so the browser does not load the page again", ctx do
    page = make(:pages, ctx.attrs, "Notes")
    {:ok, view, _html} = live(ctx.conn, "#{ctx.base}#{Helpers.page_path(page)}")

    assert {:ok, _list, _html} =
             view
             |> element(~s(header a[title="All pages"]))
             |> render_click()
             |> follow_redirect(ctx.conn, "#{ctx.base}/pages")
  end
end
