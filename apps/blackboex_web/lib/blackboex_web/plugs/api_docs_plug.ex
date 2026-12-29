defmodule BlackboexWeb.Plugs.ApiDocsPlug do
  @moduledoc """
  Serves OpenAPI spec (JSON/YAML) and Swagger UI for published APIs.
  Only serves docs for published, public APIs.
  """

  import Plug.Conn

  alias Blackboex.Apis.Api
  alias Blackboex.Docs.OpenApiGenerator
  alias Phoenix.Controller

  @security_headers %{
    "content-security-policy" =>
      "default-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; \
      object-src 'none'; base-uri 'none'; frame-ancestors 'self'"
  }

  @spec serve_spec_json(Plug.Conn.t(), Api.t(), String.t(), String.t()) :: Plug.Conn.t()
  def serve_spec_json(conn, %Api{} = api, org_slug, slug) do
    spec = build_spec(api, org_slug, slug)
    json = OpenApiGenerator.to_json(spec)

    conn
    |> put_resp_content_type("application/json")
    |> send_resp(200, json)
    |> halt()
  end

  @spec serve_spec_yaml(Plug.Conn.t(), Api.t(), String.t(), String.t()) :: Plug.Conn.t()
  def serve_spec_yaml(conn, %Api{} = api, org_slug, slug) do
    spec = build_spec(api, org_slug, slug)
    yaml = OpenApiGenerator.to_yaml(spec)

    conn
    |> put_resp_content_type("text/yaml")
    |> send_resp(200, yaml)
    |> halt()
  end

  @spec serve_swagger_ui(Plug.Conn.t(), Api.t(), String.t(), String.t()) :: Plug.Conn.t()
  def serve_swagger_ui(conn, %Api{} = api, org_slug, slug) do
    spec_url = "/api/#{org_slug}/#{slug}/openapi.json"

    conn
    |> Controller.put_secure_browser_headers(@security_headers)
    |> Controller.put_format("html")
    |> Controller.put_view(html: BlackboexWeb.ApiDocsHTML)
    |> Controller.render(:swagger_ui, api: api, spec_url: spec_url)
    |> halt()
  end

  defp build_spec(api, org_slug, slug) do
    base_url = "#{BlackboexWeb.Endpoint.url()}/api/#{org_slug}/#{slug}"
    OpenApiGenerator.generate(api, base_url: base_url)
  end
end
