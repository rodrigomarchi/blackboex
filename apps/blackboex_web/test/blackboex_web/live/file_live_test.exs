defmodule BlackboexWeb.FileLiveTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias Blackboex.Files

  setup [:register_and_log_in_user, :create_org, :create_project]

  setup %{org: org, project: project},
    do: %{path: "/orgs/#{org.slug}/projects/#{project.slug}/files"}

  defp add(ctx, name, content),
    do: file_fixture(%{project: ctx.project, name: name, content: content})

  defp open(ctx, file) do
    {:ok, view, _html} = live(ctx.conn, "#{ctx.path}?file=#{file.id}")
    view
  end

  test "without files, explains where they come from", ctx do
    {:ok, view, html} = live(ctx.conn, ctx.path)
    assert html =~ "No files yet"
    refute_has(view, "#file-search")
  end

  test "keeps what a person uploads as soon as it arrives", ctx do
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    entry = %{name: "photo.png", content: png(), type: "image/png"}
    view |> file_input("#add-files", :files, [entry]) |> render_upload("photo.png")

    assert [%{kept: true, source: "person", created_by_id: id} = file] =
             Files.list(ctx.project.id)

    assert id == ctx.user.id
    assert_has(view, "[data-role=file-card][data-id='#{file.id}'] img")
    refute_has(view, "[data-role=chosen-file]")
  end

  test "says when a file is too large", ctx do
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    entry = %{name: "a.txt", content: :binary.copy("a", Files.max_size() + 1)}
    upload = file_input(view, "#add-files", :files, [entry])
    assert {:error, [[_ref, :too_large]]} = render_upload(upload, "a.txt")
    assert render(view) =~ "It is larger than 1 MB."
    view |> element("[data-role=chosen-file] button") |> render_click()
    refute_has(view, "[data-role=chosen-file]")
    assert Files.list(ctx.project.id) == []
  end

  test "says when a file is empty", ctx do
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    file_input(view, "#add-files", :files, [%{name: "a.txt", content: ""}]) |> preflight_upload()
    view |> form("#add-files") |> render_change()
    assert render(view) =~ "It is empty."
    view |> element("[data-role=chosen-file] button") |> render_click()
    refute_has(view, "[data-role=chosen-file]")
  end

  test "filters by kind and by name", ctx do
    add(ctx, "photo.png", png())
    add(ctx, "invoice.pdf", pdf())
    {:ok, view, _html} = live(ctx.conn, ctx.path)

    html = view |> element("[data-filter=pdf]") |> render_click()
    assert html =~ "invoice.pdf"
    refute html =~ "photo.png"

    view |> element("[data-filter=all]") |> render_click()
    html = view |> form("#file-search", %{q: "photo"}) |> render_change()
    refute html =~ "invoice.pdf"
    assert view |> form("#file-search", %{q: "nothing"}) |> render_change() =~ "No file matches"
  end

  test "never opens a file of another project", ctx do
    view = open(ctx, file_fixture(%{name: "secret.txt"}))
    refute_has(view, "[data-role=file-drawer]")
  end

  test "shows what uses the file", ctx do
    file = add(ctx, "photo.png", png())
    flow = flow_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project, name: "Reader"})

    {:ok, execution} =
      Blackboex.FlowExecutions.create_execution(flow, %{"photo" => Files.reference(file)})

    table =
      table_fixture(%{
        project: ctx.project,
        name: "Proofs",
        columns: [%{name: "a", type: "file"}]
      })

    row_fixture(table, %{"a" => Files.reference(file)})
    view = open(ctx, file)
    assert_has(view, "[data-role=uses] a[href$='execution=#{execution.id}']")
    assert view |> element("[data-role=uses]") |> render() =~ "Proofs"
    assert_has(view, "[data-role=file-card]", "2")
  end

  test "shares it for some days, and stops", ctx do
    file = add(ctx, "photo.png", png())
    view = open(ctx, file)
    view |> element("[data-role=sharing] button[value='7']") |> render_click()
    url = file.project_id |> Files.get(file.id) |> Files.shared_url()
    assert_has(view, "[data-role=url]", url)
    assert render(view) =~ "in 7 days"

    view |> element("[data-role=sharing] button", "Stop") |> render_click()
    assert Files.get(file.project_id, file.id).link_token == nil
  end

  test "keeps and deletes it", ctx do
    file = add(ctx, "photo.png", png())
    view = open(ctx, file)
    assert render(view) =~ "goes away by itself"
    view |> element("[data-role=keep]") |> render_click()
    assert Files.get(file.project_id, file.id).kept

    view |> element("[title='Delete file']") |> render_click()
    view |> element("button", "Delete file") |> render_click()
    assert Files.get(file.project_id, file.id) == nil
    refute_has(view, "[data-role=file-drawer]")
  end

  test "who only reads the project changes nothing", ctx do
    file = add(ctx, "photo.png", png())
    member = user_fixture()
    membership = org_member_fixture(%{org: ctx.org, user: member, role: :member})
    assert membership.role == :member
    project_membership_fixture(%{project: ctx.project, user: member, role: :viewer})

    {:ok, view, _html} = live(log_in_user(build_conn(), member), "#{ctx.path}?file=#{file.id}")
    refute_has(view, "#add-files")
    assert render_hook(view, "share", %{value: "7"}) =~ "Not authorized."
    assert render_hook(view, "delete_file", %{}) =~ "Not authorized."
    assert %{link_token: nil} = Files.get(file.project_id, file.id)
  end
end
