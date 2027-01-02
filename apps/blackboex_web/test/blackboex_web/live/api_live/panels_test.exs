defmodule BlackboexWeb.ApiLive.PanelsTest do
  use BlackboexWeb.ConnCase, async: false

  @moduletag :liveview

  alias Blackboex.Apis
  alias Blackboex.CodeGen.Compiler
  alias Blackboex.Organizations

  setup :register_and_log_in_user

  setup %{user: user} do
    Apis.Registry.clear()

    {:ok, %{organization: org}} =
      Organizations.create_organization(user, %{name: "Test Org", slug: "testorg"})

    {:ok, api} =
      Apis.create_api(%{
        name: "Calculator",
        slug: "calculator",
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

  describe "tab switching" do
    test "chat tab shows conversation panel", %{conn: conn, api: api} do
      {:ok, _lv, html} = live(conn, api_editor(api, "chat"))
      assert html =~ "Describe what you want"
    end

    test "publish tab shows publication section", %{conn: conn, api: api} do
      {:ok, _lv, html} = live(conn, api_editor(api, "publish"))
      assert html =~ "Versions"
      assert html =~ "Authentication"
    end

    test "info tab shows API information", %{conn: conn, api: api} do
      {:ok, _lv, html} = live(conn, api_editor(api, "info"))
      assert html =~ "calculator"
      assert html =~ "computation"
    end

    test "run tab shows request builder", %{conn: conn, api: api} do
      {:ok, _lv, html} = live(conn, api_editor(api, "run"))
      assert html =~ "History"
    end

    test "switching between tabs", %{conn: conn, api: api} do
      {:ok, _lv, html} = live(conn, api_editor(api, "validation"))
      assert html =~ "Validation"

      {:ok, _lv, html} = live(conn, api_editor(api, "publish"))
      assert html =~ "No versions yet"

      {:ok, _lv, html} = live(conn, api_editor(api, "run"))
      assert html =~ "History"

      {:ok, _lv, html} = live(conn, api_editor(api, "chat"))
      # Chat is the default tab — its label appears in the tab bar.
      assert html =~ "Chat"
    end

    test "switching from chat to publish shows publish content", %{conn: conn, api: api} do
      {:ok, _lv, _html} = live(conn, api_editor(api, "chat"))

      {:ok, _lv, html} = live(conn, api_editor(api, "publish"))
      assert html =~ "Versions"
    end
  end

  describe "test history" do
    test "shows history section with snippets", %{conn: conn, api: api} do
      {:ok, _lv, html} = live(conn, api_editor(api, "run"))

      assert html =~ "History"
      assert html =~ "curl"
      assert html =~ "python"
      assert html =~ "javascript"
      assert html =~ "No requests yet"
    end

    test "clear button hidden when no history", %{conn: conn, api: api} do
      {:ok, _lv, html} = live(conn, api_editor(api, "run"))
      refute html =~ "Limpar"
    end
  end

  describe "compile state after save" do
    test "the header says if people can call it", %{conn: conn, api: api} do
      {:ok, _lv, html} = live(conn, api_editor(api, "chat"))
      assert html =~ "Not published"

      code = "def handle(_), do: %{ok: true}"
      {:ok, _module} = Compiler.compile(api, code)
      # A change that the AI did not finish takes nothing from the people who call it
      {:ok, _api} = Apis.update_api(api, %{status: "published", generation_status: "failed"})

      {:ok, view, _html} = live(conn, api_editor(api, "chat"))

      assert_has(view, "header", "Published")

      on_exit(fn ->
        Compiler.unload(api)
      end)
    end
  end
end
