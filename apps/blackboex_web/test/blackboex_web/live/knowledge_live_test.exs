defmodule BlackboexWeb.KnowledgeLiveTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias Blackboex.Files
  alias Blackboex.Knowledge

  setup [:register_and_log_in_user, :create_org, :create_project]

  setup %{org: org, project: project} do
    %{path: "/orgs/#{org.slug}/projects/#{project.slug}/knowledge"}
  end

  defp index_all(collection) do
    for document <- Knowledge.list_documents(collection.id), do: Knowledge.index(document.id)
  end

  describe "the list" do
    test "without collections, offers some to start from", ctx do
      {:ok, view, html} = live(ctx.conn, ctx.path)
      assert html =~ "Answers that come from your documents"

      {:ok, view, _html} =
        view
        |> element("a[href='#{ctx.path}/new/help']")
        |> render_click()
        |> follow_redirect(ctx.conn)

      assert has_element?(view, "input[value='Help for customers']")

      {:ok, _view, html} =
        view
        |> form("#collection-form", collection: %{language: "portuguese"})
        |> render_submit()
        |> follow_redirect(ctx.conn)

      assert html =~ "No documents yet"

      assert [%{name: "Help for customers", language: "portuguese"}] =
               Knowledge.list(ctx.project.id)
    end

    test "shows how the documents are, and deletes a collection after asking", ctx do
      collection = collection_fixture(%{project: ctx.project, name: "Manuals"})
      document_fixture(collection)
      {:ok, waiting} = Knowledge.add_text(collection, "Other", "Text")
      Knowledge.fail(waiting.id, "Broken")
      {:ok, _waiting} = Knowledge.add_text(collection, "Third", "Text")

      {:ok, view, html} = live(ctx.conn, ctx.path)
      assert view |> element("[data-role=document-count]") |> render() =~ "3"
      assert html =~ "1 reading"
      assert html =~ "1 failed"
      assert html =~ "Third"

      assert view |> element("[phx-value-verb=delete]") |> render_click() =~
               "start to fail"

      assert view |> element("#confirm-dialog-accept") |> render_click() =~ "Manuals deleted."
      assert Knowledge.list(ctx.project.id) == []
    end
  end

  describe "the settings" do
    test "the search by meaning needs an integration that has it, and a model", ctx do
      collection = collection_fixture(%{project: ctx.project})
      path = "#{ctx.path}/#{collection.id}/settings"
      {:ok, view, html} = live(ctx.conn, path)
      assert html =~ "connect one"
      assert_has(view, "button[value=meaning][disabled]")
      refute html =~ "do not have it"

      llm_integration_fixture(%{project: ctx.project, provider: "deepseek", name: "Mine"})
      {:ok, view, html} = live(ctx.conn, path)
      assert html =~ "the ones of this project do not have it"
      assert_has(view, "button[value=meaning][disabled]")

      integration = llm_integration_fixture(%{project: ctx.project, provider: "openai"})
      {:ok, view, _html} = live(ctx.conn, path)
      assert view |> element("button[value=meaning]") |> render_click() =~ "read again"
      assert view |> form("#collection-form") |> render_submit() =~ "can&#39;t be blank"

      view
      |> form("#collection-form", collection: %{model: "text-embedding-3-small"})
      |> render_submit()

      assert %{model: "text-embedding-3-small", integration_id: id} =
               Knowledge.get(ctx.project.id, collection.id)

      assert id == integration.id
    end
  end

  describe "a collection" do
    setup %{project: project, path: path} do
      collection = collection_fixture(%{project: project, name: "Help"})
      %{collection: collection, page: "#{path}/#{collection.id}"}
    end

    test "adds a text, and shows by itself when the search finds it", ctx do
      {:ok, view, _html} = live(ctx.conn, ctx.page)
      view |> element("a", "Write a text") |> render_click()

      html = view |> form("#text-form", document: %{name: "", text: "x"}) |> render_submit()
      assert html =~ "can&#39;t be blank"

      view
      |> form("#text-form", document: %{name: "Refunds", text: "A refund takes ten days."})
      |> render_submit()

      assert_has(view, "[data-role=document][data-status=waiting]")
      index_all(ctx.collection)
      assert view |> element("[data-role=document]") |> render() =~ "1 piece"
      assert view |> element("[data-role=pieces]") |> render() =~ "ten days"
    end

    test "changes, reads again and takes out a text", ctx do
      document = document_fixture(ctx.collection)
      {:ok, view, _html} = live(ctx.conn, "#{ctx.page}?open=#{document.id}")

      view |> form("#text-form", document: %{text: "Now sixty days."}) |> render_submit()
      index_all(ctx.collection)
      assert view |> element("[data-role=pieces]") |> render() =~ "Now sixty days."

      view |> element("button", "Read again") |> render_click()
      assert_has(view, "[data-role=document][data-status=waiting]")

      view |> element("button[phx-value-action=delete_document]") |> render_click()
      assert view |> element("#confirm-dialog-accept") |> render_click() =~ "No documents yet"
      assert Knowledge.list_documents(ctx.collection.id) == []
    end

    test "adds pages and files that the project has, once each", ctx do
      page =
        page_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project, title: "Holidays"})

      file = file_fixture(%{project: ctx.project, name: "rules.txt", content: "No smoking."})
      file_fixture(%{project: ctx.project, name: "photo.png", content: png()})

      {:ok, view, _html} = live(ctx.conn, "#{ctx.page}?open=pages")
      view |> element("#pick-pages button", "Holidays") |> render_click()
      refute_has(view, "#pick-pages button")

      html = view |> element("button[value=files]") |> render_click()
      refute html =~ "photo.png"
      view |> element("#pick-files button", "rules.txt") |> render_click()
      refute_has(view, "#pick-files button")

      assert [%{page_id: page_id}, %{file_id: file_id}] =
               Knowledge.list_documents(ctx.collection.id)

      assert {page_id, file_id} == {page.id, file.id}
    end

    test "a file that arrives becomes a document, and one that nobody can read does not", ctx do
      {:ok, view, _html} = live(ctx.conn, "#{ctx.page}?open=files")

      upload = fn name, content ->
        view
        |> file_input("#add-documents", :files, [%{name: name, content: content}])
        |> render_upload(name)
      end

      assert upload.("terms.md", "# Terms\nPay now.") =~ "terms.md"
      assert upload.("photo.png", png()) =~ "photo.png cannot be read"

      assert [%{name: "terms.md"}] = Knowledge.list_documents(ctx.collection.id)
      assert [%{name: "terms.md"}] = Files.list(ctx.project.id)
    end

    test "tries a question", ctx do
      document = document_fixture(ctx.collection)
      {:ok, view, _html} = live(ctx.conn, ctx.page)

      view |> form("#try-search", q: "Can I get a refund?") |> render_submit()
      html = render_async(view)
      assert html =~ "Refunds are possible for 30 days"
      assert view |> element("[data-role=hit]") |> render() =~ "Words"

      view |> element("[data-role=hit] a") |> render_click()
      assert_patched(view, "#{ctx.page}?q=Can+I+get+a+refund%3F&open=#{document.id}")
      assert_has(view, "[data-role=document-drawer]")

      view |> form("#try-search", q: "zebra") |> render_submit()
      assert render_async(view) =~ "Nothing answers"
      view |> element("a", "Back to the documents") |> render_click()
      assert_has(view, "[data-role=documents]")
    end

    test "shows how to use it", ctx do
      {:ok, _view, html} = live(ctx.conn, "#{ctx.page}?open=use")
      assert html =~ "In a chat"
    end

    test "never opens the one of another project", ctx do
      other = collection_fixture()
      assert {:error, {:live_redirect, %{to: to}}} = live(ctx.conn, "#{ctx.path}/#{other.id}")
      assert to == ctx.path
    end
  end

  test "who only reads cannot change the documents", ctx do
    collection = collection_fixture(%{project: ctx.project})
    document = document_fixture(collection)
    viewer = user_fixture()
    org_member_fixture(%{org: ctx.org, user: viewer, role: :member})
    project_membership_fixture(%{project: ctx.project, user: viewer, role: :viewer})
    conn = log_in_user(build_conn(), viewer)

    {:ok, view, _html} = live(conn, "#{ctx.path}/#{collection.id}?open=#{document.id}")
    assert view |> element("button", "Read again") |> render_click() =~ "Not authorized"
    assert render_hook(view, "delete_document", %{"id" => document.id}) =~ "Not authorized"

    {:ok, view, _html} = live(conn, "#{ctx.path}/#{collection.id}?open=files")

    html =
      view
      |> file_input("#add-documents", :files, [%{name: "a.txt", content: "a"}])
      |> render_upload("a.txt")

    assert html =~ "Not authorized"
    assert [_only_one] = Knowledge.list_documents(collection.id)
  end
end
