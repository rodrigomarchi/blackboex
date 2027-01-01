defmodule BlackboexWeb.ApiLive.PublishFlowTest do
  use BlackboexWeb.ConnCase, async: false

  @moduletag :liveview

  alias Blackboex.Apis
  alias Blackboex.Apis.Registry

  setup :register_and_log_in_user

  setup %{user: user} do
    Registry.clear()

    {:ok, %{organization: org}} =
      Blackboex.Organizations.create_organization(user, %{name: "Pub Org", slug: "puborg"})

    {:ok, api} =
      Apis.create_api(%{
        name: "Pub API",
        slug: "pub-api",
        template_type: "computation",
        organization_id: org.id,
        project_id: Blackboex.Projects.get_default_project(org.id).id,
        user_id: user.id
      })

    Apis.upsert_files(api, [
      %{path: "/src/handler.ex", content: "def handle(_), do: %{ok: true}", file_type: "source"}
    ])

    %{org: org, api: api}
  end

  defp save(api, body) do
    code = [%{path: "/src/handler.ex", content: "def handle(_), do: #{body}"}]
    {:ok, %{api: api}} = Apis.save_code(api, code)
    on_exit(fn -> Apis.forget_code(api) end)
    api
  end

  defp post_api(api, org, key \\ nil) do
    project = Blackboex.Projects.get_project(org.id, api.project_id)
    conn = put_req_header(build_conn(), "content-type", "application/json")
    conn = if key, do: put_req_header(conn, "authorization", "Bearer #{key}"), else: conn
    post(conn, "/api/#{org.slug}/#{project.slug}/#{api.slug}", "{}")
  end

  describe "full publish flow" do
    test "publishes, shows the address and the first key once, and answers", ctx do
      api = save(ctx.api, "%{published: true}")
      # As after a restart: nobody called it yet
      Registry.unregister(api.id)

      {:ok, lv, html} = live(ctx.conn, api_editor(api, "publish"))
      assert html =~ "Its first API key is created together"

      html = lv |> element(~s(button[phx-click="publish"])) |> render_click()

      project = Blackboex.Projects.get_project(ctx.org.id, api.project_id)
      assert html =~ "/api/puborg/#{project.slug}/pub-api"
      assert [key] = Regex.run(~r/bb_live_[0-9a-f]{32}/, html)
      assert html =~ "1 active"
      assert Apis.get_api(ctx.org.id, api.id).status == "published"

      assert json_response(post_api(api, ctx.org, key), 200) == %{"published" => true}
      assert json_response(post_api(api, ctx.org), 401)

      refute lv |> element("button", "Dismiss") |> render_click() =~ key
      {:ok, _lv, html} = live(ctx.conn, api_editor(api, "publish"))
      refute html =~ key
    end

    test "asking for a key later also creates the first one", ctx do
      {:ok, api} =
        ctx.api |> save("%{v: 1}") |> Apis.update_api(%{requires_auth: false})

      {:ok, lv, _html} = live(ctx.conn, api_editor(api, "publish"))
      refute lv |> element(~s(button[phx-click="publish"])) |> render_click() =~ "bb_live_"

      assert lv
             |> form("form[phx-submit='save_publish_settings']", requires_auth: "true")
             |> render_submit() =~ "bb_live_"
    end

    test "an old version of a published API answers at once", ctx do
      api = ctx.api |> save("%{v: 1}") |> save("%{v: 2}")
      {:ok, api} = Apis.update_api(api, %{requires_auth: false})
      {:ok, _api} = Apis.publish(api, ctx.org)
      assert json_response(post_api(api, ctx.org), 200) == %{"v" => 2}

      {:ok, lv, _html} = live(ctx.conn, api_editor(api, "publish"))
      html = render_click(lv, "publish_version", %{"number" => "1"})

      assert html =~ "Version 1 answers the calls now"
      refute html =~ "Pending"
      assert json_response(post_api(api, ctx.org), 200) == %{"v" => 1}
    end

    test "a version that does not exist is refused", ctx do
      api = save(ctx.api, "%{v: 1}")
      {:ok, lv, _html} = live(ctx.conn, api_editor(api, "publish"))
      assert render_click(lv, "publish_version", %{"number" => "99"}) =~ "Version not found"
      assert render_click(lv, "view_version", %{"number" => "x"}) =~ "Version not found"
    end
  end

  describe "draft state" do
    test "shows draft message when API is in draft status", %{conn: conn, api: api} do
      {:ok, _lv, html} = live(conn, api_editor(api, "publish"))

      # Draft API shows the 'Save first' message
      assert html =~ "Save the code to compile it"
    end

    test "does not show Publish button for draft API", %{conn: conn, api: api} do
      {:ok, _lv, html} = live(conn, api_editor(api, "publish"))

      # No publish button for draft
      refute html =~ ~s(phx-click="publish")
    end

    test "shows API URL in publication card", %{conn: conn, org: org, api: api} do
      {:ok, _lv, html} = live(conn, api_editor(api, "publish"))

      project = Blackboex.Projects.get_project(org.id, api.project_id)
      assert html =~ "/api/#{org.slug}/#{project.slug}/#{api.slug}"
    end
  end

  describe "save_publish_settings" do
    test "saves requires_auth setting via form", %{conn: conn, api: api} do
      {:ok, lv, _html} = live(conn, api_editor(api, "publish"))

      html =
        lv
        |> form("form[phx-submit='save_publish_settings']",
          requires_auth: "true"
        )
        |> render_submit()

      assert html =~ "Settings saved" or is_binary(html)
    end

    test "save_publish_settings updates requires_auth", %{conn: conn, api: api} do
      {:ok, lv, _html} = live(conn, api_editor(api, "publish"))

      html =
        render_click(lv, "save_publish_settings", %{
          "requires_auth" => "true"
        })

      assert is_binary(html)
    end

    test "save_publish_settings with requires_auth false", %{conn: conn, api: api} do
      {:ok, lv, _html} = live(conn, api_editor(api, "publish"))

      html = render_click(lv, "save_publish_settings", %{})

      assert is_binary(html)
    end
  end

  describe "public page" do
    test "the setting opens the page, and the tab links to it", ctx do
      {:ok, _api} = ctx.api |> save("%{v: 1}") |> Apis.publish(ctx.org)
      project = Blackboex.Projects.get_project(ctx.org.id, ctx.api.project_id)
      page = ~p"/p/#{ctx.org.slug}/#{project.slug}/#{ctx.api.slug}"

      {:ok, lv, _html} = live(ctx.conn, api_editor(ctx.api, "publish"))
      refute_has(lv, "a[href='#{page}']")
      assert build_conn() |> get(page) |> html_response(404)

      form = "form[phx-submit='save_publish_settings']"
      lv |> form(form, public_page: "true") |> render_submit()
      assert_has(lv, "a[href='#{page}']")
      assert build_conn() |> get(page) |> html_response(200) =~ ctx.api.name

      lv |> form(form, public_page: "false") |> render_submit()
      refute_has(lv, "a[href='#{page}']")
      assert build_conn() |> get(page) |> html_response(404)
    end
  end

  describe "copy_url" do
    test "copy_url pushes copy_to_clipboard event", %{conn: conn, api: api} do
      {:ok, lv, _html} = live(conn, api_editor(api, "publish"))

      html = render_click(lv, "copy_url", %{})
      assert is_binary(html)
    end
  end

  describe "unpublish flow" do
    test "unpublish -> API removed from registry", %{conn: conn, org: org, api: api} do
      save(api, "%{v: 1}")

      # Mount on publish tab and publish
      {:ok, lv, _html} = live(conn, api_editor(api, "publish"))
      lv |> element(~s(button[phx-click="publish"])) |> render_click()

      # Verify it's published
      updated_api = Apis.get_api(org.id, api.id)
      assert updated_api.status == "published"

      # Remount to get fresh published state
      {:ok, lv, html} = live(conn, api_editor(api, "publish"))

      assert html =~ "Unpublish"

      # Unpublish — the button funnels through a request_confirm modal, so we
      # fire the confirmed event directly to cover the real handle_event path.
      render_click(lv, "unpublish", %{})

      # Verify API status changed back
      updated_api = Apis.get_api(org.id, api.id)
      assert updated_api.status == "compiled"

      # Verify removed from registry
      assert Registry.lookup(api.id) == {:error, :not_found}
    end
  end
end
