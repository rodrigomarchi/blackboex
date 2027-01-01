defmodule BlackboexWeb.Plugs.DynamicApiRouter do
  @moduledoc """
  Plug that routes dynamic API requests to compiled user modules.

  Pipeline: resolve → draft access → rate_limit → auth → key_rate_limit → execute → log

  Compiled APIs that are not published need no API key, but answer only to users with access
  to the project (`DraftAccess`). For everyone else they do not exist. The tab Run of the editor also
  calls the published ones without a key.
  """

  @behaviour Plug

  alias Blackboex.Apis
  alias Blackboex.Apis.Invocation
  alias BlackboexWeb.Plugs.ApiAuth
  alias BlackboexWeb.Plugs.ApiDocsPlug
  alias BlackboexWeb.Plugs.DraftAccess
  alias BlackboexWeb.Plugs.RateLimiter

  @impl true
  @spec init(keyword()) :: keyword()
  def init(opts), do: opts

  @impl true
  @spec call(Plug.Conn.t(), keyword()) :: Plug.Conn.t()
  def call(conn, _opts) do
    with [org_slug, project_slug, slug | rest] <- conn.path_info,
         {:ok, module, metadata, api} <- resolve_api(conn, org_slug, project_slug, slug) do
      respond(conn, module, metadata, api, rest)
    else
      {:error, :shutting_down} ->
        send_json(conn, 503, %{error: "Service is shutting down"})

      {:error, :compilation_failed} ->
        send_json(conn, 500, %{error: "The code of this API does not compile"})

      _not_found ->
        send_json(conn, 404, %{error: "API not found"})
    end
  end

  defp respond(conn, _module, _metadata, api, ["docs"]),
    do: ApiDocsPlug.serve_swagger_ui(conn, api)

  defp respond(conn, _module, _metadata, api, ["openapi.json"]),
    do: ApiDocsPlug.serve_spec_json(conn, api)

  defp respond(conn, _module, _metadata, api, ["openapi.yaml"]),
    do: ApiDocsPlug.serve_spec_yaml(conn, api)

  defp respond(conn, module, metadata, api, rest),
    do: run_pipeline(conn, module, metadata, api, rest)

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

  # A key is shown only once, so who works on the API does not need one to try it. One that is sent
  # is checked
  defp maybe_authenticate(conn, %{status: "published"} = api, metadata) do
    with {:error, :missing_key} = refused <- ApiAuth.authenticate(conn, api, metadata) do
      if DraftAccess.from_editor?(conn, api), do: {:ok, conn}, else: refused
    end
  end

  defp maybe_authenticate(conn, _api, _metadata), do: {:ok, conn}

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

  defp resolve_api(conn, org_slug, project_slug, slug) do
    with %{} = api <- Apis.get_callable_api_by_path(org_slug, project_slug, slug),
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
