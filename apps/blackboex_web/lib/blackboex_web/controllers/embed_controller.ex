defmodule BlackboexWeb.EmbedController do
  @moduledoc """
  What `assets/js/embed.js` asks before it shows a form or a chat inside another site, and a page that
  is an example of such a site.
  """
  use BlackboexWeb, :controller

  alias Blackboex.Interfaces
  alias BlackboexWeb.Components.Shared.ColorSwatches

  @paths %{"form" => "/embed/f/", "chat" => "/embed/c/"}

  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, %{"token" => token}) do
    case find(token) do
      nil ->
        conn |> put_status(:not_found) |> json(%{error: "not_found"})

      page ->
        conn
        |> allow_origin(page)
        |> json(%{
          kind: page.kind,
          title: page.title,
          path: @paths[page.kind] <> page.token,
          color: ColorSwatches.css_color(page.color, page.look),
          look: page.look
        })
    end
  end

  @spec site(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def site(conn, %{"token" => token}) do
    case find(token) do
      nil -> conn |> put_status(:not_found) |> text("There is nothing here.")
      page -> render(conn, :site, page: page, page_title: page.title)
    end
  end

  # A page that does not answer now stays out of the site, and is not an error there
  defp find(token) do
    page = Interfaces.get_by_token(token)
    if page != nil and page.access == "public" and Interfaces.open?(page), do: page
  end

  # The browser gives the answer only to the sites that can show the page
  defp allow_origin(conn, page) do
    conn = put_resp_header(conn, "vary", "origin")

    case get_req_header(conn, "origin") do
      [origin] ->
        if Interfaces.shows_in?(page, origin),
          do: put_resp_header(conn, "access-control-allow-origin", origin),
          else: conn

      _none ->
        conn
    end
  end
end
