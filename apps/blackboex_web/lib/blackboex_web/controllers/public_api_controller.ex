defmodule BlackboexWeb.PublicApiController do
  use BlackboexWeb, :controller

  import BlackboexWeb.Components.Helpers, only: [api_path: 3]

  alias Blackboex.Apis
  alias Blackboex.Apis.Api

  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, %{"org_slug" => org, "project_slug" => project, "api_slug" => api}) do
    case Apis.get_public_api_by_path(org, project, api) do
      %Api{organization: org, project: project} = api ->
        url = BlackboexWeb.Endpoint.url() <> api_path(org, project, api)

        render(conn, :show, api: api, org: org, project: project, api_url: url)

      nil ->
        conn
        |> put_status(404)
        |> put_view(html: BlackboexWeb.ErrorHTML, json: BlackboexWeb.ErrorJSON)
        |> render(:"404")
    end
  end
end
