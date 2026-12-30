defmodule BlackboexWeb.FlowLive.CopyTest do
  use BlackboexWeb.ConnCase, async: true

  alias Blackboex.Flows
  alias Blackboex.Projects
  alias Blackboex.Tables

  @moduletag :liveview

  setup [:register_and_log_in_user, :create_org]

  setup %{user: user, org: org} do
    here = project_fixture(%{user: user, org: org, name: "Staging"})
    there = project_fixture(%{user: user, org: org, name: "Production"})
    table = table_fixture(%{project: here, name: "Customers", columns: [%{name: "email"}]})

    flow =
      %{user: user, org: org, project: here, name: "Orders"}
      |> flow_fixture()
      |> set_definition!(
        linear_definition([
          {"table", %{"name" => "Find", "table_id" => table.id, "operation" => "find"}},
          {"http_request",
           %{
             "name" => "Call CRM",
             "method" => "GET",
             "url" => "https://crm.example",
             "auth_type" => "bearer",
             "auth_config" => %{"token" => "typed-token"}
           }}
        ])
      )

    %{here: here, there: there, table: table, flow: flow}
  end

  defp base(org, project), do: "/orgs/#{org.slug}/projects/#{project.slug}"
  defp copy_path(c, query \\ ""), do: "#{base(c.org, c.here)}/flows/#{c.flow.id}/copy#{query}"

  test "makes a copy in the same project", c do
    {:ok, view, _html} = live(c.conn, copy_path(c))
    assert has_element?(view, "#copy-name[value='Orders (copy)']")

    view |> form("#duplicate-form", %{name: "Orders 2"}) |> render_submit()
    assert [copy] = for(f <- Flows.list_for_project(c.here.id), f.name == "Orders 2", do: f)
    assert_redirect(view, "#{base(c.org, c.here)}/flows/#{copy.id}/edit")
  end

  test "sends it to another project, and later shows only what changed", c do
    {:ok, view, _html} = live(c.conn, copy_path(c, "?to=project"))
    view |> element("#project-picker button", "Production") |> render_click()

    assert_has(view, "[data-role='plan-item'][data-action='create']")
    assert element(view, "[data-role='missing-env']") |> render() =~ "CALL_CRM_TOKEN"
    refute render(view) =~ "typed-token"

    view |> element("[data-testid='flow-send']") |> render_click()
    assert_has(view, "[data-role='transfer-done']")
    assert [sent] = Flows.list_for_project(c.there.id)
    assert has_element?(view, "a[href='#{base(c.org, c.there)}/flows/#{sent.id}/edit']")
    assert Tables.get_by_slug(c.there.id, "customers")

    query = "?to=project&project=#{c.there.id}"
    {:ok, view, _html} = live(c.conn, copy_path(c, query))
    assert_has(view, "[data-testid='flow-send'][disabled]")

    set_definition!(
      c.flow,
      linear_definition([{"delay", %{"name" => "Wait", "duration_ms" => 5}}])
    )

    {:ok, view, _html} = live(c.conn, copy_path(c, query))
    assert_has(view, "[data-action='update'] [data-role='changed-step'][data-node-id='n2']")
    view |> element("[data-testid='flow-send']") |> render_click()
    assert [%{origin: "copied"}, _first] = Flows.list_versions(sent)
  end

  test "says why a table does not fit, and shows the list again after a change there", c do
    other =
      table_fixture(%{
        project: c.there,
        name: "Customers",
        columns: [%{name: "email", type: "number"}]
      })

    path = copy_path(c, "?to=project&project=#{c.there.id}")
    {:ok, view, _html} = live(c.conn, path)
    assert_has(view, "[data-action='conflict']")
    assert_has(view, "[data-testid='flow-send'][disabled]")

    {:ok, _table} = Tables.delete(other)
    {:ok, view, _html} = live(c.conn, path)
    table_fixture(%{project: c.there, name: "Customers", columns: [%{name: "email"}]})
    assert view |> element("[data-testid='flow-send']") |> render_click() =~ "changed meanwhile"
    assert Flows.list_for_project(c.there.id) == []
  end

  test "downloads a file without secrets", c do
    {:ok, view, _html} = live(c.conn, copy_path(c, "?to=file"))
    assert_has(view, "[data-role='package-contents']")
    view |> element("[data-testid='flow-export']") |> render_click()
    assert_push_event(view, "download_file", %{content: content, filename: filename})
    assert filename == "#{c.flow.slug}.json"
    refute content =~ "typed-token"
    assert {:ok, _package} = Flows.decode_package(content)
  end

  describe "who can" do
    setup c do
      %{user: member} = org_member_fixture(%{org: c.org}) |> Blackboex.Repo.preload(:user)
      project_membership_fixture(%{project: c.here, user: member, role: :viewer})
      %{member: member, conn: log_in_user(build_conn(), member)}
    end

    test "a person who only sees the flow does not copy it here", c do
      {:ok, view, _html} = live(c.conn, copy_path(c))
      assert view |> form("#duplicate-form") |> render_submit() =~ "Not authorized"
      assert length(Flows.list_for_project(c.here.id)) == 1
    end

    test "only the projects where the person edits are there, until the last moment", c do
      {:ok, _view, html} = live(c.conn, copy_path(c, "?to=project&project=#{c.there.id}"))
      assert html =~ "There is no other project"

      membership = project_membership_fixture(%{project: c.there, user: c.member, role: :editor})
      {:ok, view, _html} = live(c.conn, copy_path(c, "?to=project&project=#{c.there.id}"))
      {:ok, _membership} = Projects.update_project_member_role(membership, :viewer)

      assert view |> element("[data-testid='flow-send']") |> render_click() =~ "Not authorized"
      assert Flows.list_for_project(c.there.id) == []
    end
  end

  describe "a file" do
    defp choose(view, content) do
      view
      |> file_input("#import-form", :package, [
        %{name: "orders.json", content: content, type: "application/json"}
      ])
      |> render_upload("orders.json")
    end

    test "shows what it brings, and then brings it", c do
      file = c.flow |> Flows.pack() |> Flows.encode_package()
      {:ok, view, _html} = live(c.conn, "#{base(c.org, c.there)}/flows/import")
      choose(view, file)
      assert_has(view, "[data-role='transfer-route']")
      assert Flows.list_for_project(c.there.id) == []

      view |> element("[data-testid='flow-import']") |> render_click()
      assert_has(view, "[data-role='transfer-done']")
      assert [flow] = Flows.list_for_project(c.there.id)
      assert [%{summary: "From orders.json"}] = Flows.list_versions(flow)

      view |> element("button", "Import another file") |> render_click()
      assert_has(view, "#import-form")
    end

    test "that is something else says so, and another one can come", c do
      {:ok, view, _html} = live(c.conn, "#{base(c.org, c.there)}/flows/import")
      assert choose(view, "{}") =~ "not a file that Blackboex exported"
      assert_has(view, "#import-form")
    end
  end
end
