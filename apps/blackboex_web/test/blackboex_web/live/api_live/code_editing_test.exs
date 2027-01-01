defmodule BlackboexWeb.ApiLive.CodeEditingTest do
  # Not async: the registry of compiled code is one for the whole system
  use BlackboexWeb.ConnCase, async: false

  @moduletag :liveview

  alias Blackboex.Apis

  setup [:register_and_log_in_user, :create_org]

  setup %{org: org, user: user} do
    {:ok, api} =
      Apis.create_api_with_files(%{
        name: "By hand",
        organization_id: org.id,
        project_id: Blackboex.Projects.get_default_project(org.id).id,
        user_id: user.id
      })

    on_exit(fn -> Apis.forget_code(api) end)
    %{api: api}
  end

  defp edit(lv, text, path \\ "/src/handler.ex"),
    do: render_hook(lv, "edit_file", %{"field" => path, "value" => text})

  defp save(lv) do
    lv |> element("button[phx-click=save_code]") |> render_click()
    render_async(lv, 5000)
  end

  test "an empty API is written, saved and ready to publish without AI", ctx do
    {:ok, lv, _html} = live(ctx.conn, api_editor(ctx.api, "chat"))
    assert_has(lv, "#api-file--src-handler-ex[phx-hook=CodeEditor][data-save-event=save_code]")
    assert_has(lv, "#api-code[data-unsaved=false]")

    edit(lv, "def handle(%{\"n\" => n}), do: %{double: n * 2}\n")
    assert_has(lv, "#api-code[data-unsaved=true]")
    assert_has(lv, "[title='Not saved']")

    html = save(lv)
    assert html =~ "The code compiles, but the tests fail"
    assert_has(lv, "#api-code[data-unsaved=false]")

    api = Apis.get_api(ctx.org.id, ctx.api.id)
    assert api.status == "compiled"
    assert {:ok, %{body: %{"double" => 6}}} = Apis.call(api, "POST", [], %{"n" => 3})
    assert [%{source: "manual_edit", created_by_id: id}] = Apis.list_versions(api.id)
    assert id == ctx.user.id

    {:ok, _lv, html} = live(ctx.conn, api_editor(api, "publish"))
    assert html =~ "Ready to publish"
  end

  test "code that does not compile stays in the editor, with the reason", ctx do
    {:ok, lv, _html} = live(ctx.conn, api_editor(ctx.api, "chat"))
    edit(lv, "def handle(_), do: missing()")

    html = save(lv)
    assert html =~ "Not saved: the code does not compile"
    assert html =~ "missing"
    assert_has(lv, "#api-code[data-unsaved=true]")
    assert Apis.get_api(ctx.org.id, ctx.api.id).status == "draft"

    html = lv |> element("button", "Discard") |> render_click()
    refute html =~ "does not compile"
    assert_has(lv, "#api-code[data-unsaved=false]")
  end

  test "changes stay when the person looks at another file", ctx do
    {:ok, lv, _html} = live(ctx.conn, api_editor(ctx.api, "chat"))
    edit(lv, "# mine")
    lv |> element("[role=treeitem][phx-value-path='/test/handler_test.ex']") |> render_click()
    lv |> element("[role=treeitem][phx-value-path='/src/handler.ex']") |> render_click()
    assert_has(lv, "#api-file--src-handler-ex[data-value='# mine']")
  end

  test "the documentation is a page until the person edits it", ctx do
    {:ok, lv, _html} = live(ctx.conn, api_editor(ctx.api, "chat"))
    lv |> element("[role=treeitem][phx-value-path='/README.md']") |> render_click()
    refute_has(lv, "#api-file--README-md")
    lv |> element("button", "Edit") |> render_click()
    assert_has(lv, "#api-file--README-md[data-language=markdown]")
  end

  test "files that the platform writes, or that do not exist, cannot change", ctx do
    {:ok, lv, _html} = live(ctx.conn, api_editor(ctx.api, "chat"))
    edit(lv, "x", "/docs/openapi.json")
    edit(lv, "x", "/src/other.ex")
    assert_has(lv, "#api-code[data-unsaved=false]")
  end

  describe "files" do
    defp create(lv, name, kind \\ nil) do
      lv |> element("button[title='New file']") |> render_click()
      if kind, do: lv |> element("#file-dialog button[value=#{kind}]") |> render_click()
      lv |> form("#file-form", %{"name" => name}) |> render_submit()
    end

    defp row(path), do: "[role=treeitem][phx-value-path='#{path}']"

    test "a new file is saved together with the code that uses it", ctx do
      {:ok, lv, _html} = live(ctx.conn, api_editor(ctx.api, "chat"))

      create(lv, "Price Rules")
      assert_has(lv, "#api-file--src-price_rules-ex")
      assert_has(lv, row("/src/price_rules.ex"))
      assert Apis.get_file(ctx.api.id, "/src/price_rules.ex") == nil

      edit(lv, "defmodule PriceRules do\n  def two, do: 2\nend\n", "/src/price_rules.ex")
      edit(lv, "def handle(_), do: %{result: PriceRules.two()}\n")
      assert save(lv) =~ "The code compiles"

      api = Apis.get_api(ctx.org.id, ctx.api.id)
      assert {:ok, %{body: %{"result" => 2}}} = Apis.call(api, "POST", [], %{})
      assert_has(lv, "#api-code[data-unsaved=false]")
    end

    test "tests and documents go to their folders, and the dialog shows where", ctx do
      {:ok, lv, _html} = live(ctx.conn, api_editor(ctx.api, "chat"))
      create(lv, "prices", "test")
      assert_has(lv, row("/test/prices_test.ex"))

      lv |> element("button[title='New file']") |> render_click()
      lv |> element("#file-dialog button[value=doc]") |> render_click()
      html = lv |> form("#file-form", %{"name" => "How to call"}) |> render_change()
      assert html =~ "/docs/how_to_call.md"
    end

    test "a name that exists or that makes no file is refused in the dialog", ctx do
      {:ok, lv, _html} = live(ctx.conn, api_editor(ctx.api, "chat"))
      assert create(lv, "Handler") =~ "There is already a file with this name"
      assert lv |> form("#file-form", %{"name" => "!"}) |> render_submit() =~ "letter"
      assert_has(lv, "#api-code[data-unsaved=false]")
    end

    test "a file gets another name with what was written in it", ctx do
      {:ok, _saved} =
        Apis.save_code(ctx.api, [%{path: "/src/a.ex", content: "defmodule A do\nend\n"}])

      {:ok, lv, _html} = live(ctx.conn, api_editor(ctx.api, "chat"))
      lv |> element(row("/src/a.ex")) |> render_click()
      edit(lv, "defmodule A do\n  # mine\nend\n", "/src/a.ex")
      lv |> element("button[phx-click=rename_file][phx-value-path='/src/a.ex']") |> render_click()
      lv |> form("#file-form", %{"name" => "b"}) |> render_submit()

      refute_has(lv, row("/src/a.ex"))
      save(lv)
      assert Apis.get_file(ctx.api.id, "/src/a.ex") == nil
      assert Apis.get_file(ctx.api.id, "/src/b.ex").content =~ "# mine"
    end

    test "a file goes away when the code is saved, and Discard brings it back", ctx do
      {:ok, _saved} =
        Apis.save_code(ctx.api, [%{path: "/src/a.ex", content: "defmodule A do\nend\n"}])

      {:ok, lv, _html} = live(ctx.conn, api_editor(ctx.api, "chat"))

      delete = fn ->
        lv |> element(row("/src/a.ex")) |> render_click()
        button = "button[phx-click=request_confirm][phx-value-path='/src/a.ex']"
        assert lv |> element(button) |> render_click() =~ "Delete a.ex?"
        lv |> element("#confirm-dialog-accept") |> render_click()
        refute_has(lv, "#confirm-dialog")
        refute_has(lv, row("/src/a.ex"))
      end

      delete.()
      lv |> element("button", "Discard") |> render_click()
      assert_has(lv, row("/src/a.ex"))

      # A file that is in use stays, and the last "Saved" does not stay over the reason
      edit(lv, "def handle(_), do: %{v: A.two()}")
      edit(lv, "defmodule A do\n  def two, do: 2\nend\n", "/src/a.ex")
      assert save(lv) =~ "Saved."
      delete.()
      html = save(lv)
      assert html =~ "A is not allowed: it is not written here"
      refute html =~ "Saved."

      edit(lv, "def handle(_), do: %{v: 1}")
      save(lv)
      assert Apis.get_file(ctx.api.id, "/src/a.ex") == nil
    end

    test "the handler and what the platform writes stay", ctx do
      {:ok, lv, _html} = live(ctx.conn, api_editor(ctx.api, "chat"))
      refute_has(lv, "button[phx-click=rename_file][phx-value-path='/src/handler.ex']")

      for path <- ["/src/handler.ex", "/docs/openapi.json", "/src/none.ex"] do
        render_hook(lv, "delete_file", %{"path" => path})
        render_hook(lv, "rename_file", %{"path" => path})
      end

      refute_has(lv, "#file-form")
      assert_has(lv, "#api-code[data-unsaved=false]")
    end
  end

  test "the AI waits for what is not saved", ctx do
    {:ok, lv, _html} = live(ctx.conn, api_editor(ctx.api, "chat"))
    edit(lv, "# mine")
    html = render_hook(lv, "send_chat", %{"chat_input" => "change it"})
    assert html =~ "Save or discard your changes first"
  end

  test "saving again without changes says so", ctx do
    {:ok, _saved} = Apis.save_code(ctx.api, [])
    {:ok, lv, _html} = live(ctx.conn, api_editor(ctx.api, "chat"))

    assert lv |> element("button[phx-click=save_code]") |> render_click() =~
             "There is nothing new to save"
  end

  test "who only reads the project cannot save", ctx do
    reader = user_fixture()
    org_member_fixture(%{org: ctx.org, user: reader, role: :member})
    project = Blackboex.Projects.get_project(ctx.org.id, ctx.api.project_id)
    project_membership_fixture(%{project: project, user: reader, role: :viewer})

    {:ok, lv, _html} = build_conn() |> log_in_user(reader) |> live(api_editor(ctx.api, "chat"))
    refute_has(lv, "button[phx-click=save_code]")
    refute_has(lv, "button[title='New file']")
    render_hook(lv, "new_file", %{})
    refute_has(lv, "#file-form")
    edit(lv, "# theirs")
    assert render_hook(lv, "save_code", %{}) =~ "Not authorized"
    assert Apis.get_api(ctx.org.id, ctx.api.id).status == "draft"
  end
end
