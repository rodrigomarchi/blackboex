defmodule BlackboexWeb.ListsTest do
  @moduledoc "What the cards of each list show. `ThingListTest` has what all the lists do."
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias Blackboex.Apis
  alias Blackboex.Flows
  alias Blackboex.Pages
  alias Blackboex.Playgrounds
  alias Blackboex.Projects

  setup [:register_and_log_in_user, :create_org, :create_project]
  setup ctx, do: %{base: "/orgs/#{ctx.org.slug}/projects/#{ctx.project.slug}"}

  defp mine(ctx, more), do: Map.merge(Map.take(ctx, [:user, :org, :project]), more)
  defp open(ctx, path), do: live(ctx.conn, ctx.base <> path)

  defp ask(view, verb, thing),
    do: view |> element("[phx-value-verb=#{verb}][phx-value-id='#{thing.id}']") |> render_click()

  test "a list with nothing makes nothing, and shows how to start", ctx do
    for path <- ~w(/flows /apis /playgrounds /pages) do
      {:ok, view, _html} = open(ctx, path)
      assert_has(view, "[data-role=start-points] a[href='#{ctx.base}#{path}/new/blank']")
    end

    assert Pages.list_for_project(ctx.project.id) == []
    assert Playgrounds.list_for_project(ctx.project.id) == []
  end

  describe "flows" do
    test "show their steps and their last runs", ctx do
      flow = active_flow_fixture(mine(ctx, %{name: "Orders"}))
      flow_fixture(mine(ctx, %{name: "New one"}))

      run =
        %{flow: flow}
        |> flow_execution_fixture()
        |> Ecto.Changeset.change(status: "failed")
        |> Blackboex.Repo.update!()

      {:ok, view, html} = open(ctx, "/flows")
      assert html =~ "No steps yet"
      assert html =~ "Never ran"

      assert_has(
        view,
        "[data-role=flow-picture][data-steps='#{length(flow.definition["nodes"])}']"
      )

      assert_has(view, "[data-id='#{flow.id}'] [data-role=last-run]", "Failed just now")

      assert_has(
        view,
        "a[data-status=failed][href='#{ctx.base}/flows/#{flow.id}/edit?execution=#{run.id}']"
      )

      view |> element("[data-filter=active]") |> render_click()
      assert_has(view, "[data-role=thing-card]", "Orders")
      refute_has(view, "[data-role=thing-card]", "New one")
    end
  end

  describe "APIs" do
    test "show how to call them and how much they are used", ctx do
      api = api_fixture(mine(ctx, %{name: "Prices"}))

      {:ok, api} =
        Apis.update_api(api, %{
          status: "published",
          requires_auth: true,
          example_response: %{"total" => 42}
        })

      invocation_log_fixture(%{api_id: api.id})
      invocation_log_fixture(%{api_id: api.id, status_code: 500})

      {:ok, view, html} = open(ctx, "/apis")
      assert html =~ "/api/#{ctx.org.slug}/#{ctx.project.slug}/#{api.slug}"
      assert html =~ "&quot;total&quot;: 42"
      assert html =~ "Needs a key"
      assert_has(view, "[data-role=total]", "2")
      assert_has(view, "[data-role=errors]", "1 error")
    end

    test "say when AI is working on one", ctx do
      api = api_fixture(mine(ctx, %{}))
      {:ok, _api} = Apis.update_api(api, %{generation_status: "generating"})
      {:ok, _view, html} = open(ctx, "/apis")
      assert html =~ "AI is working"
    end
  end

  test "playgrounds show their code and how the last run went", ctx do
    playground = playground_fixture(mine(ctx, %{code: "# Sum\nIO.puts(1 + 1)\n"}))
    execution_fixture(%{playground: playground, status: "error"})

    {:ok, view, html} = open(ctx, "/playgrounds")
    assert html =~ "IO.puts(1 + 1)"
    assert html =~ "2 lines"
    assert_has(view, "[data-role=last-run]", "Failed just now")
  end

  describe "projects" do
    test "show what is inside, what waits and what failed", ctx do
      flow = active_flow_fixture(mine(ctx, %{}))

      for status <- ~w(failed completed) do
        %{flow: flow}
        |> flow_execution_fixture()
        |> Ecto.Changeset.change(status: status)
        |> Blackboex.Repo.update!()
      end

      approval_fixture(mine(ctx, %{}))
      {:ok, view, _html} = live(ctx.conn, "/orgs/#{ctx.org.slug}/projects")
      card = "[data-id='#{ctx.project.id}']"
      assert_has(view, "#{card} [data-role=failed][href='#{ctx.base}/flows']", "1 failed today")
      assert_has(view, "#{card} [data-role=waiting]", "1 waiting")
      assert_has(view, "#{card} [title='2 flows']")
    end

    test "go away with all that is in them, after saying what it is", ctx do
      page_fixture(mine(ctx, %{}))
      {:ok, view, _html} = live(ctx.conn, "/orgs/#{ctx.org.slug}/projects")
      assert ask(view, "delete", ctx.project) =~ "there is no way back: 1 page."
      view |> element("#confirm-dialog-accept") |> render_click()
      assert_redirect(view, "/orgs/#{ctx.org.slug}/projects")
      assert Projects.get_project(ctx.org.id, ctx.project.id) == nil
    end

    test "each person changes only the ones where they are an admin", ctx do
      {:ok, %{project: other}} = Projects.create_project(ctx.org, ctx.user, %{name: "Other"})
      member = user_fixture()
      org_member_fixture(%{org: ctx.org, user: member})
      project_membership_fixture(%{project: ctx.project, user: member, role: :admin})
      project_membership_fixture(%{project: other, user: member, role: :editor})

      {:ok, view, _html} =
        ctx.conn |> log_in_user(member) |> live("/orgs/#{ctx.org.slug}/projects")

      assert_has(view, "[phx-value-verb=rename][phx-value-id='#{ctx.project.id}']")
      assert_has(view, "[data-id='#{other.id}']")
      refute_has(view, "[phx-value-verb][phx-value-id='#{other.id}']")

      render_hook(view, "list:ask", %{verb: "delete", id: other.id})
      assert render_hook(view, "list:delete", %{}) =~ "Not authorized."
      assert Projects.get_project(ctx.org.id, other.id)
    end
  end

  describe "another project" do
    setup ctx do
      {:ok, %{project: other}} = Projects.create_project(ctx.org, ctx.user, %{name: "Sales"})
      %{other: other}
    end

    test "gets a flow, an API and a playground", ctx do
      flow = flow_fixture(mine(ctx, %{}))
      api = api_fixture(mine(ctx, %{}))
      playground = playground_fixture(mine(ctx, %{}))

      for {path, thing} <- [{"/flows", flow}, {"/apis", api}, {"/playgrounds", playground}] do
        {:ok, view, _html} = open(ctx, path)
        ask(view, "move", thing)
        view |> form("#list-move-search", search: "sal") |> render_change()

        html =
          view |> element("#list-move [phx-value-id='#{ctx.other.id}']") |> render_click()

        assert html =~ "#{thing.name} is now in Sales."
        assert Blackboex.Repo.reload!(thing).project_id == ctx.other.id
      end
    end

    test "does not get a flow that works with others", ctx do
      flow = flow_fixture(mine(ctx, %{}))
      other = flow_fixture(mine(ctx, %{}))
      {:ok, flow} = Flows.set_error_flow(flow, other.id)

      {:ok, view, _html} = open(ctx, "/flows")
      ask(view, "move", flow)

      assert view |> element("#list-move [phx-value-id='#{ctx.other.id}']") |> render_click() =~
               "Choose Copy"
    end

    test "is only one where the person can create", ctx do
      member = user_fixture()
      org_member_fixture(%{org: ctx.org, user: member})
      project_membership_fixture(%{project: ctx.project, user: member, role: :editor})
      project_membership_fixture(%{project: ctx.other, user: member, role: :viewer})
      flow = flow_fixture(mine(ctx, %{}))

      {:ok, view, _html} = ctx.conn |> log_in_user(member) |> live(ctx.base <> "/flows")
      ask(view, "move", flow)
      assert_has(view, "[data-role=no-project]")
      assert render_hook(view, "list:move", %{id: ctx.other.id}) =~ "Not authorized."
      assert Blackboex.Repo.reload!(flow).project_id == ctx.project.id
    end
  end

  describe "pages" do
    setup ctx do
      [a, b] = for title <- ~w(Alpha Beta), do: page_fixture(mine(ctx, %{title: title}))

      inside =
        page_fixture(
          mine(ctx, %{title: "Inside", parent_id: a.id, content: "# Title\n\nThe **first** words"})
        )

      %{a: a, b: b, inside: inside}
    end

    defp titles(view) do
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("[data-role=page-row] a.block")
      |> Enum.map(&(&1 |> LazyHTML.text() |> String.trim()))
    end

    defp drop(view, page, parent_id, index) do
      render_hook(view, "move_node", %{
        "node_id" => page.id,
        "new_parent_id" => parent_id,
        "new_index" => index
      })
    end

    test "are one inside the other, and can hide", ctx do
      {:ok, view, html} = open(ctx, "/pages")
      assert titles(view) == ~w(Alpha Inside Beta)
      assert html =~ "The first words"

      view |> element("[data-role=page-row] button[phx-click=toggle]") |> render_click()
      assert titles(view) == ~w(Alpha Beta)
    end

    test "say where they are in a search", ctx do
      {:ok, view, _html} = open(ctx, "/pages?q=inside")
      assert titles(view) == ~w(Inside)
      assert_has(view, "[data-role=page-row] p", "Alpha")
    end

    test "move by dragging and from the menu", ctx do
      {:ok, view, _html} = open(ctx, "/pages")
      drop(view, ctx.b, "", 0)
      assert_reply(view, %{moved: true})
      assert titles(view) == ~w(Beta Alpha Inside)

      drop(view, ctx.inside, ctx.b.id, 0)
      assert titles(view) == ~w(Beta Inside Alpha)

      view |> element("[phx-click=step][phx-value-id='#{ctx.a.id}']", "Move up") |> render_click()
      assert titles(view) == ~w(Alpha Beta Inside)
    end

    test "do not move where they do not fit", ctx do
      foreign = page_fixture(%{})
      {:ok, view, _html} = open(ctx, "/pages")
      assert drop(view, ctx.a, ctx.inside.id, 0) =~ "does not fit inside itself"
      assert_reply(view, %{moved: false})
      assert drop(view, ctx.a, foreign.id, 0) =~ "could not be moved"
      assert drop(view, foreign, "", 0) =~ "could not be moved"
      assert titles(view) == ~w(Alpha Inside Beta)
    end

    test "stay in place for who only reads", ctx do
      member = user_fixture()
      org_member_fixture(%{org: ctx.org, user: member})
      project_membership_fixture(%{project: ctx.project, user: member, role: :viewer})
      {:ok, view, _html} = ctx.conn |> log_in_user(member) |> live(ctx.base <> "/pages")
      refute_has(view, "[data-tree-grip]")
      drop(view, ctx.b, "", 0)
      assert titles(view) == ~w(Alpha Inside Beta)
    end
  end
end
