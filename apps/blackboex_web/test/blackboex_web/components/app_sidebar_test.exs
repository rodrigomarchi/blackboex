defmodule BlackboexWeb.Components.AppSidebarTest do
  use BlackboexWeb.ConnCase, async: true

  alias BlackboexWeb.Areas

  @moduletag :liveview

  @menu "#app-sidebar-desktop"

  setup [:register_and_log_in_user, :create_org, :create_project]

  setup %{org: org, project: project} do
    org_path = "/orgs/#{org.slug}"
    %{org_path: org_path, base: "#{org_path}/projects/#{project.slug}"}
  end

  defp open(conn, path) do
    {:ok, view, _html} = live(conn, path)
    view
  end

  test "a project has all its areas, in the same order", ctx do
    view = open(ctx.conn, "#{ctx.base}/tables")

    areas =
      view |> render() |> LazyHTML.from_document() |> LazyHTML.query("#{@menu} [data-area]")

    assert LazyHTML.attribute(areas, "data-area") ==
             Enum.map(Areas.project(), &to_string(&1.key))

    for area <- Areas.project(),
        do: assert_has(view, "#{@menu} a[href='#{ctx.base}#{area.path}']", area.title)
  end

  test "shows the area of each screen, also below it", ctx do
    for {path, area} <- [
          {"", "overview"},
          {"/tables/new", "tables"},
          {"/usage/apis", "usage"},
          {"/settings/env-vars", "settings"}
        ] do
      view = open(ctx.conn, ctx.base <> path)
      assert_has(view, "#{@menu} [aria-current=page][data-area=#{area}]")
    end

    view = open(ctx.conn, "#{ctx.org_path}/projects/new")
    assert_has(view, "#{@menu} [aria-current=page][data-area=projects]")
  end

  test "an organization has its own areas", ctx do
    view = open(ctx.conn, "#{ctx.org_path}/members")
    assert_has(view, "#{@menu} [aria-current=page][data-area=members]")
    assert_has(view, "#{@menu} [data-area=activity]")
    refute_has(view, "#{@menu} [data-area=flows]")
  end

  test "only who can see the activity has it in the menu", ctx do
    member =
      %{org: ctx.org, role: :member} |> org_member_fixture() |> Blackboex.Repo.preload(:user)

    view = open(log_in_user(build_conn(), member.user), "#{ctx.org_path}/projects")
    refute_has(view, "#{@menu} [data-area=activity]")
  end

  test "another project opens in the same area", ctx do
    other = project_fixture(%{user: ctx.user, org: ctx.org, name: "Shop"})
    view = open(ctx.conn, "#{ctx.base}/tables")
    view |> element("#{@menu} [data-testid=project-switch]") |> render_click()
    view |> form("#app-sidebar-desktop-switcher-search", %{search: "sho"}) |> render_change()

    path = "#{ctx.org_path}/projects/#{other.slug}/tables"
    assert_has(view, "#{@menu} [data-role=switcher-list] a[href='#{path}']", "Shop")
  end

  test "goes to the other organizations of the person", ctx do
    other = org_fixture(%{user: ctx.user, name: "Second"})
    stranger = org_fixture(%{name: "Stranger"})
    view = open(ctx.conn, "#{ctx.org_path}/projects")
    view |> element("#{@menu} [data-testid=project-switch]") |> render_click()

    others = "#{@menu} [data-role=other-organizations]"
    assert_has(view, "#{others} a[href='/orgs/#{other.slug}/projects']", "Second")
    refute_has(view, others, stranger.name)
  end

  test "an organization opens in its projects", ctx do
    assert redirected_to(get(ctx.conn, ctx.org_path)) == "#{ctx.org_path}/projects"
  end
end
