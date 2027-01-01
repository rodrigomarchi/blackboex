defmodule BlackboexWeb.StartLiveTest do
  use BlackboexWeb.ConnCase, async: true
  use Oban.Testing, repo: Blackboex.Repo

  @moduletag :liveview

  alias Blackboex.Agents.KickoffWorker
  alias Blackboex.Apis
  alias Blackboex.Flows
  alias Blackboex.Interfaces
  alias Blackboex.Pages
  alias Blackboex.Playgrounds
  alias Blackboex.Projects
  alias BlackboexWeb.Areas
  alias BlackboexWeb.Starters

  setup [:register_and_log_in_user, :create_org, :create_project]
  setup ctx, do: %{base: "/orgs/#{ctx.org.slug}/projects/#{ctx.project.slug}"}

  @kinds [:flows, :apis, :playgrounds, :pages, :forms, :chats, :tables, :knowledge]

  test "every way to start of every kind has its screen", ctx do
    for kind <- @kinds do
      path = ctx.base <> Areas.get(kind).path <> "/new"
      {:ok, view, html} = live(ctx.conn, path)
      assert html =~ Starters.about(kind).lead

      for starter <- Starters.all(kind) do
        assert_has(view, "[data-starter='#{starter.id}']")
        to = if starter[:to], do: "#{ctx.base}#{Areas.get(kind).path}/#{starter.to}"
        assert {:ok, _view, _html} = live(ctx.conn, to || "#{path}/#{starter.id}")
      end
    end
  end

  test "a chat says only what it makes", ctx do
    for {id, says} <- [
          {"support", "The table that it uses"},
          {"documents", "The documents that it searches"}
        ] do
      assert {:ok, _view, html} = live(ctx.conn, ctx.base <> "/chats/new/#{id}")
      assert html =~ says
    end

    {:ok, _view, html} = live(ctx.conn, ctx.base <> "/chats/new/team")
    refute html =~ "The table that"
    refute html =~ "The documents that"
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

  test "says what is wrong with the name, as a sentence", ctx do
    for path <- ["#{ctx.base}/flows/new/blank", "/orgs/#{ctx.org.slug}/projects/new"],
        {name, error} <- [
          {"   ", "The name can&#39;t be blank."},
          {String.duplicate("a", 300), "The name should be at most"}
        ] do
      {:ok, view, _html} = live(ctx.conn, path)
      html = view |> form("#start-form", name: name) |> render_submit()
      assert html =~ error
      refute html =~ "slug"
    end
  end

  defp create(ctx, path, fields) do
    {:ok, view, _html} = live(ctx.conn, ctx.base <> path)

    view
    |> form("#start-form", fields)
    |> render_submit()
    |> follow_redirect(ctx.conn)
  end

  test "a ready flow, API, playground and page have all that they need", ctx do
    {:ok, _view, html} = create(ctx, "/flows/new/hello_world", name: "Hello")
    assert html =~ "Hello"

    assert [%{name: "Hello", definition: %{"nodes" => [_ | _]}}] =
             Flows.list_for_project(ctx.project.id)

    [%{id: id} | _] = ready = for starter <- Starters.all(:apis), starter[:category], do: starter
    assert length(ready) > 10
    {:ok, _view, _html} = create(ctx, "/apis/new/#{id}", name: "Quote")
    assert [%{status: "compiled", template_id: ^id}] = Apis.list_for_project(ctx.project.id)

    {:ok, _view, _html} = create(ctx, "/playgrounds/new/enum_basics", name: "Lists")
    assert [%{name: "Lists", code: code}] = Playgrounds.list_for_project(ctx.project.id)
    assert code =~ "Enum.map"

    {:ok, _view, _html} = create(ctx, "/pages/new/plan", name: "Launch")
    assert [%{title: "Launch", content: content}] = Pages.list_for_project(ctx.project.id)
    assert content =~ "## Goal"
  end

  test "the ready ones have categories, in the address", ctx do
    {:ok, view, _html} = live(ctx.conn, ctx.base <> "/apis/new")
    assert_has(view, "[data-starter=describe]")
    html = view |> element("[data-role=ready-to-use] nav a", "Webhooks") |> render_click()
    assert_patch(view, ctx.base <> "/apis/new?category=Webhooks")
    assert html =~ "GitHub Webhook Handler"
    refute html =~ "Shipping Quote"
  end

  test "AI makes the first version from a description", ctx do
    for {path, type} <- [
          {"/flows", "flow"},
          {"/apis", "api"},
          {"/playgrounds", "playground"},
          {"/pages", "page"}
        ] do
      fields = [name: "Described", text: "Say good morning"]
      assert {:ok, _view, _html} = create(ctx, path <> "/new/describe", fields)

      assert_enqueued(
        worker: KickoffWorker,
        args: %{subject_type: type, trigger_message: "Say good morning"}
      )
    end
  end

  test "a page can start inside another one", ctx do
    parent = page_fixture(Map.take(ctx, [:user, :org, :project]))
    path = "/pages/new?parent=#{parent.id}"
    {:ok, view, _html} = live(ctx.conn, ctx.base <> path)

    {:ok, view, html} =
      view |> element("[data-starter=meeting]") |> render_click() |> follow_redirect(ctx.conn)

    assert html =~ "New page inside #{parent.title}"
    view |> form("#start-form", name: "Monday") |> render_submit()
    assert [%{children: [%{page: %{title: "Monday"}}]}] = Pages.list_page_tree(ctx.project.id)
  end

  test "a project only needs a name", ctx do
    {:ok, view, html} = live(ctx.conn, "/orgs/#{ctx.org.slug}/projects/new")
    assert html =~ "You choose who else enters"
    view |> form("#start-form", name: "Sales") |> render_submit()
    assert Enum.any?(Projects.list_user_projects(ctx.org.id, ctx.user.id), &(&1.name == "Sales"))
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
