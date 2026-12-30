defmodule BlackboexWeb.Plugs.DynamicApiRouter do
  @moduledoc """
  Plug that routes dynamic API requests to compiled user modules.

  Pipeline: resolve → draft access → rate_limit → auth → key_rate_limit → execute → log

  Compiled APIs that are not published need no API key, but answer only to users with access
  to the project (`DraftAccess`). For everyone else they do not exist.
  """

  @behaviour Plug

  alias Blackboex.Apis
  alias Blackboex.Apis.Invocation
  alias BlackboexWeb.Plugs.ApiAuth
  alias BlackboexWeb.Plugs.ApiDocsPlug
  alias BlackboexWeb.Plugs.DraftAccess
  alias BlackboexWeb.Plugs.RateLimiter

  @doc_paths ~w(docs openapi.json openapi.yaml)

  @impl true
  @spec init(keyword()) :: keyword()
  def init(opts), do: opts

  @impl true
  @spec call(Plug.Conn.t(), keyword()) :: Plug.Conn.t()
  def call(conn, _opts) do
    case conn.path_info do
      [org_slug, project_slug, slug | rest]
      when project_slug not in @doc_paths ->
        dispatch(conn, org_slug, project_slug, slug, rest)

      [org_slug, slug | rest] ->
        dispatch_legacy(conn, org_slug, slug, rest)

      _ ->
        send_json(conn, 404, %{error: "API not found"})
    end
  end

  # 3-part path: /api/:org_slug/:project_slug/:api_slug/*rest
  # Falls back to legacy 2-part dispatch when the triple-key lookup fails,
  # preserving backward compat for /api/:org/:api/:sub-path URLs.
  defp dispatch(conn, org_slug, project_slug, slug, rest) do
    case resolve_api(conn, [org_slug, project_slug, slug]) do
      {:error, :not_found} ->
        # project_slug may actually be the api_slug in the legacy 2-part format
        dispatch_legacy(conn, org_slug, project_slug, [slug | rest])

      result ->
        respond(conn, result, org_slug, slug, rest)
    end
  end

  # Legacy 2-part path: /api/:org_slug/:api_slug/*rest (backward compat)
  defp dispatch_legacy(conn, org_slug, slug, rest),
    do: respond(conn, resolve_api(conn, [org_slug, slug]), org_slug, slug, rest)

  defp respond(conn, {:ok, _module, _metadata, api}, org_slug, slug, [doc_path])
       when doc_path in @doc_paths,
       do: serve_docs(conn, api, org_slug, slug, doc_path)

  defp respond(conn, {:ok, module, metadata, api}, _org_slug, _slug, rest),
    do: run_pipeline(conn, module, metadata, api, rest)

  defp respond(conn, {:error, :shutting_down}, _org_slug, _slug, _rest),
    do: send_json(conn, 503, %{error: "Service is shutting down"})

  defp respond(conn, {:error, :not_found}, _org_slug, _slug, _rest),
    do: send_json(conn, 404, %{error: "API not found"})

  defp respond(conn, {:error, :compilation_failed}, _org_slug, _slug, _rest),
    do: send_json(conn, 500, %{error: "The code of this API does not compile"})

  defp serve_docs(conn, api, org_slug, slug, "docs") do
    ApiDocsPlug.serve_swagger_ui(conn, api, org_slug, slug)
  end

  defp serve_docs(conn, api, org_slug, slug, "openapi.json") do
    ApiDocsPlug.serve_spec_json(conn, api, org_slug, slug)
  end

  defp serve_docs(conn, api, org_slug, slug, "openapi.yaml") do
    ApiDocsPlug.serve_spec_yaml(conn, api, org_slug, slug)
  end

  defp run_pipeline(conn, module, metadata, api, rest) do
    start_time = System.monotonic_time(:millisecond)

    result =
      with {:ok, conn} <- maybe_rate_limit(conn, api, metadata),
           {:ok, conn} <- maybe_authenticate(conn, api, metadata),
           {:ok, conn} <- RateLimiter.check_key_rate(conn) do
        {resp_conn, error_msg} = Invocation.run(%{conn | path_info: rest}, api, module)
        {:ok, resp_conn, error_msg}
      end

    duration_ms = System.monotonic_time(:millisecond) - start_time

    case result do
      {:ok, result_conn, error_msg} ->
        Invocation.log(conn, result_conn, api, duration_ms, error_msg)
        result_conn

      {:error, :rate_limited, retry_after} ->
        resp_conn =
          conn
          |> Plug.Conn.put_resp_header("retry-after", to_string(retry_after))
          |> send_json(429, %{error: "Rate limit exceeded", retry_after: retry_after})

        Invocation.log(conn, resp_conn, api, duration_ms)
        resp_conn

      {:error, auth_reason} ->
        resp_conn = send_auth_error(conn, auth_reason)
        Invocation.log(conn, resp_conn, api, duration_ms)
        resp_conn
    end
  end

  defp maybe_rate_limit(conn, api, metadata) do
    if api.status == "published" do
      RateLimiter.check_rate(conn, metadata)
    else
      RateLimiter.check_rate_draft(conn)
    end
  end

  defp maybe_authenticate(conn, api, metadata) do
    if api.status == "published" do
      ApiAuth.authenticate(conn, api, metadata)
    else
      {:ok, conn}
    end
  end

  defp send_auth_error(conn, :missing_key) do
    send_json(conn, 401, %{
      error: "API key required",
      hint: "Pass via Authorization: Bearer bb_live_... header"
    })
  end

  defp send_auth_error(conn, :invalid) do
    send_json(conn, 401, %{error: "Invalid API key"})
  end

  defp send_auth_error(conn, :revoked) do
    send_json(conn, 401, %{error: "API key has been revoked"})
  end

  defp send_auth_error(conn, :expired) do
    send_json(conn, 401, %{error: "API key has expired"})
  end

  # `path` is `[org_slug, project_slug, api_slug]`, or `[org_slug, api_slug]` in the legacy format
  defp resolve_api(conn, path) do
    with %{} = api <- Apis.get_callable_api_by_path(path),
         true <- DraftAccess.allowed?(conn, api) do
      with {:ok, module, metadata} <- Invocation.load(api), do: {:ok, module, metadata, api}
    else
      _missing_or_hidden -> {:error, :not_found}
    end
  end

  defp send_json(conn, status, body) do
    conn
    |> Plug.Conn.put_resp_content_type("application/json")
    |> Plug.Conn.send_resp(status, Jason.encode!(body))
    |> Plug.Conn.halt()
  end
end
