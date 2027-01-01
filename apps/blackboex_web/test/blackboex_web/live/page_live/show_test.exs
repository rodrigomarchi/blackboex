defmodule BlackboexWeb.PageLive.ShowTest do
  use BlackboexWeb.ConnCase, async: true

  alias Blackboex.Pages
  alias Blackboex.Projects
  alias Blackboex.Samples

  @moduletag :liveview

  setup :register_and_log_in_user

  setup %{user: user} do
    org = org_fixture(%{user: user, materialize_samples: true})
    project = Projects.get_default_project(org.id)
    %{org: org, project: project, base: "/orgs/#{org.slug}/projects/#{project.slug}"}
  end

  defp guide_page(project, id),
    do: Enum.find(Samples.guide(project.id), &(&1.sample.id == id)).page

  test "shows the page, its titles and the pages around it", ctx do
    page = guide_page(ctx.project, "flows")
    {:ok, view, html} = live(ctx.conn, "#{ctx.base}/pages/#{page.slug}")

    assert html =~ ~s(id="what-starts-a-flow")
    assert has_element?(view, ~s(aside a[href="#what-starts-a-flow"]), "What starts a flow")
    assert has_element?(view, ~s([data-role="guide-section"] a), "The AI step")
    assert has_element?(view, ~s([data-testid="guide-previous"]), "Your first automation")
    assert has_element?(view, ~s([data-testid="guide-next"]), "Every step of a flow")
    assert has_element?(view, ~s([data-testid="guide-open"][href="#{ctx.base}/flows"]))
    refute html =~ "{{flow:"
  end

  test "the first page is about the whole product, not about a screen", ctx do
    page = guide_page(ctx.project, "welcome")
    {:ok, view, _html} = live(ctx.conn, "#{ctx.base}/pages/#{page.slug}")
    refute_has(view, ~s([data-testid="guide-open"]))
  end

  test "opens screens of the project and of the organization, and only what exists", ctx do
    for %{page: page} <- Samples.guide(ctx.project.id) do
      {:ok, view, _html} = live(ctx.conn, "#{ctx.base}/pages/#{page.slug}")

      if has_element?(view, ~s([data-testid="guide-open"])) do
        {:error, {:live_redirect, %{to: to}}} =
          view |> element(~s([data-testid="guide-open"])) |> render_click()

        assert ctx.conn |> get(to) |> html_response(200)
      end
    end

    people = guide_page(ctx.project, "people")
    {:ok, view, _html} = live(ctx.conn, "#{ctx.base}/pages/#{people.slug}")
    assert_has(view, ~s([data-testid="guide-open"][href="/orgs/#{ctx.org.slug}/members"]))
  end

  test "every page of the guide opens", ctx do
    for %{page: page} <- Samples.guide(ctx.project.id) do
      {:ok, _view, html} = live(ctx.conn, "#{ctx.base}/pages/#{page.slug}")
      assert html =~ "document-markdown"
    end
  end

  test "a copy opens in the editor", ctx do
    page = guide_page(ctx.project, "tables")
    {:ok, view, _html} = live(ctx.conn, "#{ctx.base}/pages/#{page.slug}")

    {:error, {:live_redirect, %{to: to}}} =
      view |> element(~s([data-testid="guide-copy"])) |> render_click()

    copy =
      ctx.project.id
      |> Pages.list_page_tree()
      |> Enum.map(& &1.page)
      |> Enum.find(&(&1.title == "Copy of Tables"))

    assert to == "#{ctx.base}/pages/#{copy.slug}/edit"
    assert copy.content == page.content
    assert copy.sample_uuid == nil
  end

  test "the guide is not edited, and other pages are not only read", ctx do
    guide = guide_page(ctx.project, "tables")
    own = page_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project})

    assert {:error, {:live_redirect, %{to: to}}} =
             live(ctx.conn, "#{ctx.base}/pages/#{guide.slug}/edit")

    assert to == "#{ctx.base}/pages/#{guide.slug}"

    assert {:error, {:live_redirect, %{to: to}}} = live(ctx.conn, "#{ctx.base}/pages/#{own.slug}")
    assert to == "#{ctx.base}/pages/#{own.slug}/edit"

    assert {:error, {:live_redirect, %{to: to}}} = live(ctx.conn, "#{ctx.base}/pages/nothing")
    assert to == "#{ctx.base}/pages"
  end

  describe "the Guide link" do
    test "opens the page of the screen", ctx do
      {:ok, view, _html} = live(ctx.conn, "#{ctx.base}/tables")
      link = ~s(#app-sidebar-desktop [data-testid="guide-link"])
      assert has_element?(view, link <> ~s([href="/orgs/#{ctx.org.slug}/guide?screen=%2Ftables"]))

      conn = get(ctx.conn, "/orgs/#{ctx.org.slug}/guide?screen=/tables")
      assert redirected_to(conn) == "#{ctx.base}/pages/#{guide_page(ctx.project, "tables").slug}"
    end

    test "opens the first page for a screen that has none", ctx do
      for query <- ["", "?screen=/nothing", "?screen[]=x"] do
        conn = get(ctx.conn, "/orgs/#{ctx.org.slug}/guide#{query}")
        welcome = guide_page(ctx.project, "welcome").slug
        assert redirected_to(conn) == "#{ctx.base}/pages/#{welcome}"
      end
    end

    test "says why when the person is not in the project", ctx do
      member = user_fixture()
      org_member_fixture(%{org: ctx.org, user: member, role: :member})

      conn = ctx.conn |> recycle() |> log_in_user(member) |> get("/orgs/#{ctx.org.slug}/guide")
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "Ask an admin"
    end

    test "says why when the project was deleted", ctx do
      {:ok, _project} = Projects.delete_project(ctx.project)
      conn = get(ctx.conn, "/orgs/#{ctx.org.slug}/guide?screen=/tables")
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "was deleted"
    end
  end
end
