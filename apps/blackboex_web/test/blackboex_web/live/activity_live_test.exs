defmodule BlackboexWeb.ActivityLiveTest do
  use BlackboexWeb.ConnCase, async: true

  alias Blackboex.Audit
  alias Blackboex.Organizations
  alias Blackboex.Projects

  @moduletag :liveview

  setup [:register_and_log_in_user, :create_project]

  setup %{org: org, project: project, user: user} do
    Audit.track(user_id: user.id, ip_address: "203.0.113.7")
    {:ok, project} = Projects.update_project(project, %{name: "Shop"})
    Audit.track(user_id: nil, ip_address: nil)
    %{path: "/orgs/#{org.slug}/activity", project: project}
  end

  defp entries(html) do
    html
    |> LazyHTML.from_document()
    |> LazyHTML.query("[data-role=activity-entry]")
    |> Enum.map(&(&1 |> LazyHTML.text() |> String.split() |> Enum.join(" ")))
  end

  test "each line says who did what", %{conn: conn, path: path, user: user} do
    {:ok, view, html} = live(conn, path)

    assert hd(entries(html)) =~ "#{user.email} changed the settings of the project Shop name"

    assert has_element?(view, "[data-role=activity] time[title*='203.0.113.7']")
    assert has_element?(view, "nav a", "Activity")
  end

  test "the work of the other screens appears here", context do
    %{conn: conn, path: path, org: org, user: user} = context
    {:ok, settings, _html} = live(conn, "/orgs/#{org.slug}/settings/general")
    settings |> element("[phx-value-field=activity_days][value='90']") |> render_click()
    settings |> form("#org-settings-form") |> render_submit()
    assert Organizations.get_organization(org.id).activity_days == 90

    {:ok, _view, html} = live(conn, path)
    assert hd(entries(html)) =~ "#{user.email} changed the settings of the organization"
    assert html =~ "stays for 90 days"
  end

  test "filters stay in the address", %{conn: conn, path: path, project: project, user: user} do
    Audit.record(project, "project.deleted")
    {:ok, view, _html} = live(conn, path)

    assert view |> element("[data-filter=gone]") |> render_click() |> entries() |> length() == 1
    assert_patch(view, "#{path}?kind=gone")

    html = view |> form("#activity-filters", person: "server", days: "7") |> render_change()
    assert [line] = entries(html)
    assert line =~ "The server deleted the project"
    assert_patch(view, "#{path}?person=server&kind=gone&days=7")

    html = view |> form("#activity-filters", person: user.id) |> render_change()
    assert entries(html) == []
    assert html =~ "Nothing here"
  end

  test "a wrong address shows everything", %{conn: conn, path: path} do
    {:ok, _view, html} = live(conn, path <> "?person=x&kind=nothing&days=-1&page=zero")
    assert entries(html) != []
  end

  test "long lists have pages", %{conn: conn, path: path, project: project} do
    for _n <- 1..Audit.page_size(), do: Audit.record(project, "project.updated")
    {:ok, view, html} = live(conn, path)
    assert length(entries(html)) == Audit.page_size()

    others = view |> element("a", "Next") |> render_click() |> entries()
    assert length(others) in 1..5
  end

  test "the file has what the filters show", %{conn: conn, path: path, project: project} do
    Audit.record(project, "project.deleted")
    conn = get(conn, "#{path}/export?kind=gone")

    assert [_header, line, ""] = conn |> response(200) |> String.split("\r\n")
    assert line =~ "The server,deleted the project,Shop"
    assert get_resp_header(conn, "content-disposition") |> hd() =~ "activity.csv"
  end

  describe "a member" do
    setup %{org: org, conn: conn} do
      member = user_fixture()
      {:ok, _membership} = Organizations.add_member(org, member, :member)
      %{conn: log_in_user(recycle(conn), member)}
    end

    test "sees nothing of it", %{conn: conn, path: path, org: org} do
      assert {:error, {:live_redirect, %{to: to}}} = live(conn, path)
      assert to == "/orgs/#{org.slug}"
      assert conn |> get(path <> "/export") |> response(404)

      {:ok, view, _html} = live(conn, "/orgs/#{org.slug}/members")
      refute has_element?(view, "nav a", "Activity")
    end
  end
end
