defmodule BlackboexWeb.Plugs.DynamicApiRouter do
  @moduledoc """
  Plug that routes dynamic API requests to compiled user modules.

  Pipeline: resolve → draft access → rate_limit → auth → key_rate_limit → execute → log

  Compiled APIs that are not published need no API key, but answer only to users with access
  to the project (`DraftAccess`). For everyone else they do not exist.
  """

  @behaviour Plug

  alias Blackboex.Apis
  alias Blackboex.Apis.Analytics
  alias Blackboex.Apis.Registry
  alias Blackboex.CodeGen.Compiler
  alias Blackboex.CodeGen.HandlerRuntime
  alias Blackboex.CodeGen.Sandbox
  alias Blackboex.ProjectEnvVars
  alias Blackboex.Telemetry.Events
  alias BlackboexWeb.Plugs.ApiAuth
  alias BlackboexWeb.Plugs.ApiDocsPlug
  alias BlackboexWeb.Plugs.DraftAccess
  alias BlackboexWeb.Plugs.RateLimiter

  @doc_paths ~w(docs openapi.json openapi.yaml)

  require Logger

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
        env = ProjectEnvVars.load_runtime_map(api.project_id)
        {resp_conn, error_msg} = execute_module(conn, module, rest, env)
        {:ok, resp_conn, error_msg}
      end

    duration_ms = System.monotonic_time(:millisecond) - start_time

    case result do
      {:ok, result_conn, error_msg} ->
        log_request(conn, result_conn, metadata, api, duration_ms, error_msg)
        result_conn

      {:error, :rate_limited, retry_after} ->
        resp_conn =
          conn
          |> Plug.Conn.put_resp_header("retry-after", to_string(retry_after))
          |> send_json(429, %{error: "Rate limit exceeded", retry_after: retry_after})

        log_request(conn, resp_conn, metadata, api, duration_ms)
        resp_conn

      {:error, auth_reason} ->
        resp_conn = send_auth_error(conn, auth_reason)
        log_request(conn, resp_conn, metadata, api, duration_ms)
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
      load(api)
    else
      _missing_or_hidden -> {:error, :not_found}
    end
  end

  defp load(api) do
    case Registry.lookup(api.id) do
      {:ok, module, metadata} -> {:ok, module, metadata, api}
      {:error, :not_found} -> compile(api)
      {:error, :shutting_down} -> {:error, :shutting_down}
    end
  end

  defp compile(api) do
    case Compiler.compile_files(api, Apis.list_source_files(api.id)) do
      {:ok, module} ->
        register(api, module)
        Logger.info("Compiled API #{api.id} on demand")

        metadata = %{
          requires_auth: api.requires_auth,
          visibility: api.visibility,
          api_id: api.id
        }

        {:ok, module, metadata, api}

      {:error, reason} ->
        Logger.warning("API #{api.id} does not compile: #{inspect(reason)}")
        {:error, :compilation_failed}
    end
  end

  # The request goes on without the registry: the next one compiles again
  defp register(api, module) do
    Registry.register(api.id, module,
      requires_auth: api.requires_auth,
      visibility: api.visibility
    )
  rescue
    error ->
      Logger.warning("Registry.register failed for API #{api.id}: #{Exception.message(error)}")
  catch
    :exit, reason ->
      Logger.warning("Registry.register exited for API #{api.id}: #{inspect(reason)}")
  end

  defp execute_module(conn, module, rest, env) do
    conn = %{conn | path_info: rest, script_name: conn.script_name}

    case Sandbox.execute_plug(module, conn, timeout: 30_000, env: env) do
      {:ok, result_conn} ->
        {result_conn, extract_error_from_response(result_conn)}

      {:error, :timeout} ->
        error = "API execution timed out"
        Logger.warning("API execution timeout: #{inspect(module)}")
        {send_json(conn, 504, %{error: error}), error}

      {:error, :memory_exceeded} ->
        error = "API execution exceeded memory limit"
        Logger.warning("API execution memory exceeded: #{inspect(module)}")
        {send_json(conn, 503, %{error: error}), error}

      {:error, {:exception, message}} ->
        sanitized = HandlerRuntime.sanitize(message, env)
        Logger.error("API execution error: #{inspect(module)} — #{sanitized}")
        {send_json(conn, 500, %{error: "API execution failed", detail: sanitized}), sanitized}

      {:error, {:runtime, reason}} ->
        sanitized = reason |> inspect() |> HandlerRuntime.sanitize(env)
        Logger.error("API runtime error: #{inspect(module)} — #{sanitized}")
        {send_json(conn, 500, %{error: "API execution failed", detail: sanitized}), sanitized}
    end
  end

  defp log_request(conn, result_conn, metadata, api, duration_ms, error_message \\ nil) do
    Events.emit_api_request(%{
      duration_ms: duration_ms,
      api_id: metadata.api_id,
      method: conn.method,
      status_code: result_conn.status
    })

    ip = conn.remote_ip |> :inet.ntoa() |> to_string()

    Analytics.log_invocation(%{
      api_id: metadata.api_id,
      project_id: api.project_id,
      api_key_id:
        case result_conn.assigns do
          %{api_key: %{id: id}} -> id
          _ -> nil
        end,
      method: conn.method,
      path: "/" <> Enum.join(conn.path_info, "/"),
      status_code: result_conn.status,
      duration_ms: duration_ms,
      request_body_size: raw_body_size(conn.assigns[:raw_body]),
      response_body_size: byte_size(result_conn.resp_body || ""),
      ip_address: ip,
      error_message: error_message
    })
  end

  defp raw_body_size(nil), do: 0
  defp raw_body_size(body) when is_binary(body), do: byte_size(body)
  defp raw_body_size(body) when is_list(body), do: body |> IO.iodata_length()

  defp extract_error_from_response(%{assigns: %{handler_error: detail}}) when is_binary(detail),
    do: detail

  defp extract_error_from_response(%{status: status, resp_body: body})
       when status >= 400 and is_binary(body) and byte_size(body) > 0 do
    case Jason.decode(body) do
      {:ok, %{"detail" => detail}} when is_binary(detail) -> detail
      _ -> nil
    end
  end

  defp extract_error_from_response(_), do: nil

  defp send_json(conn, status, body) do
    conn
    |> Plug.Conn.put_resp_content_type("application/json")
    |> Plug.Conn.send_resp(status, Jason.encode!(body))
    |> Plug.Conn.halt()
  end
end
