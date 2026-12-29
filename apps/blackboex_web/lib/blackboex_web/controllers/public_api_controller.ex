defmodule BlackboexWeb.PublicApiController do
  use BlackboexWeb, :controller

  alias Blackboex.Apis
  alias Blackboex.Apis.Api

  @spec show_project(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show_project(conn, %{
        "org_slug" => org_slug,
        "project_slug" => project_slug,
        "api_slug" => api_slug
      }),
      do: render_page(conn, [org_slug, project_slug, api_slug])

  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, %{"org_slug" => org_slug, "api_slug" => api_slug}),
    do: render_page(conn, [org_slug, api_slug])

  defp render_page(conn, path) do
    case Apis.get_public_api_by_path(path) do
      %Api{organization: org, project: project} = api ->
        url =
          Enum.join([BlackboexWeb.Endpoint.url(), "api", org.slug, project.slug, api.slug], "/")

        render(conn, :show, api: api, org: org, api_url: url)

      nil ->
        conn
        |> put_status(404)
        |> put_view(html: BlackboexWeb.ErrorHTML, json: BlackboexWeb.ErrorJSON)
        |> render(:"404")
    end
  end
end
