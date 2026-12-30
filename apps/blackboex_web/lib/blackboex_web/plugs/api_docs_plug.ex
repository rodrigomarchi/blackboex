defmodule BlackboexWeb.Plugs.ApiDocsPlug do
  @moduledoc """
  Serves OpenAPI spec (JSON/YAML) and Swagger UI for published APIs.
  The API comes with its organization and project, which are in its address.
  """

  import BlackboexWeb.Components.Helpers, only: [api_path: 3]
  import Plug.Conn

  alias Blackboex.Apis.Api
  alias Blackboex.Docs.OpenApiGenerator
  alias Phoenix.Controller

  @security_headers %{
    "content-security-policy" =>
      "default-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; \
      object-src 'none'; base-uri 'none'; frame-ancestors 'self'"
  }

  @spec serve_spec_json(Plug.Conn.t(), Api.t()) :: Plug.Conn.t()
  def serve_spec_json(conn, %Api{} = api) do
    spec = build_spec(api)
    json = OpenApiGenerator.to_json(spec)

    conn
    |> put_resp_content_type("application/json")
    |> send_resp(200, json)
    |> halt()
  end

  @spec serve_spec_yaml(Plug.Conn.t(), Api.t()) :: Plug.Conn.t()
  def serve_spec_yaml(conn, %Api{} = api) do
    spec = build_spec(api)
    yaml = OpenApiGenerator.to_yaml(spec)

    conn
    |> put_resp_content_type("text/yaml")
    |> send_resp(200, yaml)
    |> halt()
  end

  @spec serve_swagger_ui(Plug.Conn.t(), Api.t()) :: Plug.Conn.t()
  def serve_swagger_ui(conn, %Api{} = api) do
    spec_url = api_path(api.organization, api.project, api) <> "/openapi.json"

    conn
    |> Controller.put_secure_browser_headers(@security_headers)
    |> Controller.put_format("html")
    |> Controller.put_view(html: BlackboexWeb.ApiDocsHTML)
    |> Controller.render(:swagger_ui, api: api, spec_url: spec_url)
    |> halt()
  end

  defp build_spec(api) do
    base_url = BlackboexWeb.Endpoint.url() <> api_path(api.organization, api.project, api)
    OpenApiGenerator.generate(api, base_url: base_url)
  end
end
