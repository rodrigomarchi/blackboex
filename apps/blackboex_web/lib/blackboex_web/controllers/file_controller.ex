defmodule BlackboexWeb.FileController do
  @moduledoc """
  Opens and downloads files. `show/2` is for who sees the project, or a page that has a key
  (`BlackboexWeb.FileAccess`), and `shared/2` for who has an address that somebody shared.

  A browser only shows images and PDF files. Everything else is a download, so a page inside a file
  never runs here.
  """
  use BlackboexWeb, :controller

  alias Blackboex.Files
  alias Blackboex.Files.ContentType
  alias BlackboexWeb.FileAccess
  alias BlackboexWeb.UserAuth

  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, %{"id" => id} = params) do
    user = conn.assigns.current_scope && conn.assigns.current_scope.user

    case FileAccess.fetch(id, params["key"], user) do
      nil when user == nil and not is_map_key(params, "key") ->
        UserAuth.require_authenticated_user(conn, [])

      nil ->
        not_found(conn)

      file ->
        send_content(conn, file, params["download"] == nil, "private, max-age=3600")
    end
  end

  # Without cache: when somebody stops sharing, it stops at once
  @spec shared(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def shared(conn, %{"token" => token}) do
    case Files.get_shared(token) do
      nil -> not_found(conn)
      file -> send_content(conn, file, true, "no-store")
    end
  end

  defp send_content(conn, file, inline?, cache) do
    inline? = inline? and ContentType.safe_inline?(file.content_type)

    conn =
      conn
      |> put_resp_header("content-type", file.content_type)
      |> put_resp_header("content-disposition", disposition(inline?, file.name))
      |> put_resp_header("cache-control", cache)
      |> send_chunked(200)

    Enum.reduce_while(Files.stream(file), conn, fn piece, conn ->
      case chunk(conn, piece) do
        {:ok, conn} -> {:cont, conn}
        {:error, _closed} -> {:halt, conn}
      end
    end)
  end

  defp disposition(inline?, name) do
    kind = if inline?, do: "inline", else: "attachment"
    "#{kind}; filename*=UTF-8''#{URI.encode(name, &URI.char_unreserved?/1)}"
  end

  defp not_found(conn) do
    conn
    |> put_status(404)
    |> put_view(html: BlackboexWeb.ErrorHTML)
    |> render(:"404", what: :file)
  end
end
