defmodule BlackboexWeb.FileControllerTest do
  use BlackboexWeb.ConnCase, async: true

  alias Blackboex.Files
  alias BlackboexWeb.FileAccess

  setup [:register_and_log_in_user, :create_org, :create_project]

  defp header(conn, name), do: conn |> get_resp_header(name) |> hd()

  describe "GET /files/:id" do
    test "shows an image or a PDF, and downloads the others", ctx do
      photo = file_fixture(%{project: ctx.project, name: "photo #1.png", content: png()})
      conn = get(ctx.conn, FileAccess.path(photo))
      assert response(conn, 200) == png()
      assert header(conn, "content-type") == "image/png"
      assert header(conn, "content-disposition") == "inline; filename*=UTF-8''photo%20%231.png"
      assert header(conn, "x-content-type-options") == "nosniff"

      conn = get(ctx.conn, FileAccess.path(photo) <> "?download=1")
      assert header(conn, "content-disposition") =~ "attachment"

      page = file_fixture(%{project: ctx.project, name: "a.html", content: "<script>"})
      conn = get(ctx.conn, FileAccess.path(page))
      assert header(conn, "content-disposition") =~ "attachment"
    end

    test "is only for the people of the project", ctx do
      path = FileAccess.path(file_fixture())
      assert ctx.conn |> get(path) |> response(404)
      assert ctx.conn |> get(~p"/files/x") |> response(404)
      assert build_conn() |> get(path) |> redirected_to() =~ "/users/log-in"
    end

    test "a key opens only its file, for some time" do
      file = file_fixture()
      path = FileAccess.signed_path(Files.reference(file), file.project_id)
      assert build_conn() |> get(path) |> response(200) == "some notes"

      other = file_fixture()
      [_path, key] = String.split(path, "?")
      assert build_conn() |> get("/files/#{other.id}?#{key}") |> response(404)

      # A page can only open the files of its own project
      wrong = FileAccess.signed_path(Files.reference(other), file.project_id)
      assert build_conn() |> get(wrong) |> response(404)

      old =
        Phoenix.Token.sign(BlackboexWeb.Endpoint, "file", {file.project_id, file.id},
          signed_at: System.system_time(:second) - 3 * 86_400
        )

      assert build_conn() |> get(~p"/files/#{file.id}?#{[key: old]}") |> response(404)
    end

    test "says that it is not there after somebody deletes it", ctx do
      file = file_fixture(%{project: ctx.project})
      Files.delete(file)
      assert ctx.conn |> get(FileAccess.path(file)) |> response(404)
    end
  end

  describe "GET /d/:token" do
    test "opens a shared file until it stops" do
      {file, url} = Files.share(file_fixture(), 1)
      path = URI.parse(url).path
      conn = get(build_conn(), path)
      assert response(conn, 200) == "some notes"
      assert header(conn, "cache-control") == "no-store"

      Files.stop_sharing(file)
      assert build_conn() |> get(path) |> response(404)
    end
  end
end
