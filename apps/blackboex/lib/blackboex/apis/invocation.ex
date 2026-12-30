defmodule Blackboex.Apis.Invocation do
  @moduledoc """
  Runs an API: finds or compiles its code, runs it in the sandbox and records the call.

  The public URL and the AI nodes of the flows use the same path. Who may call the API is
  decided before.
  """

  alias Blackboex.Apis
  alias Blackboex.Apis.Analytics
  alias Blackboex.Apis.Api
  alias Blackboex.Apis.Registry
  alias Blackboex.CodeGen.BufferedConnAdapter
  alias Blackboex.CodeGen.Compiler
  alias Blackboex.CodeGen.HandlerRuntime
  alias Blackboex.CodeGen.Sandbox
  alias Blackboex.ProjectEnvVars
  alias Blackboex.Telemetry.Events

  require Logger

  @timeout_ms 30_000

  @doc "The compiled code of the API, compiled now when it is not in the registry."
  @spec load(Api.t()) ::
          {:ok, module(), map()} | {:error, :shutting_down | :compilation_failed}
  def load(%Api{} = api) do
    with {:error, :not_found} <- Registry.lookup(api.id), do: compile(api)
  end

  @doc "Calls the API from inside the platform. The status and the body are what a client gets."
  @spec call(Api.t(), String.t(), [String.t()], map()) ::
          {:ok, %{status: pos_integer(), body: term()}}
          | {:error, :shutting_down | :compilation_failed}
  def call(%Api{} = api, method, path, params) do
    with {:ok, module, _metadata} <- load(api) do
      conn = BufferedConnAdapter.request(method, path, params)
      started = System.monotonic_time(:millisecond)
      {answered, error} = run(conn, api, module)
      log(conn, answered, api, System.monotonic_time(:millisecond) - started, error)
      {:ok, %{status: answered.status, body: decode(answered.resp_body)}}
    end
  end

  @doc "Runs the code for a request and answers it. Returns the error, when there is one."
  @spec run(Plug.Conn.t(), Api.t(), module()) :: {Plug.Conn.t(), String.t() | nil}
  def run(conn, %Api{} = api, module) do
    env = ProjectEnvVars.load_runtime_map(api.project_id)

    options = [timeout: @timeout_ms, env: env, project_id: api.project_id]

    case Sandbox.execute_plug(module, conn, options) do
      {:ok, answered} -> {answered, handler_error(answered)}
      {:error, reason} -> refuse(conn, module, failure(reason, env))
    end
  end

  @doc "Records the call in the metrics and in the log of the API."
  @spec log(Plug.Conn.t(), Plug.Conn.t(), Api.t(), non_neg_integer(), String.t() | nil) :: term()
  def log(conn, answered, %Api{} = api, duration_ms, error \\ nil) do
    Events.emit_api_request(%{
      duration_ms: duration_ms,
      api_id: api.id,
      method: conn.method,
      status_code: answered.status
    })

    Analytics.log_invocation(%{
      api_id: api.id,
      project_id: api.project_id,
      api_key_id: get_in(answered.assigns, [:api_key, Access.key(:id)]),
      method: conn.method,
      path: "/" <> Enum.join(conn.path_info, "/"),
      status_code: answered.status,
      duration_ms: duration_ms,
      request_body_size: IO.iodata_length(conn.assigns[:raw_body] || ""),
      response_body_size: byte_size(answered.resp_body || ""),
      ip_address: conn.remote_ip |> :inet.ntoa() |> to_string(),
      error_message: error
    })
  end

  # ── Private ──────────────────────────────────────────────────

  defp compile(api) do
    case Compiler.compile_files(api, Apis.list_source_files(api.id)) do
      {:ok, module} ->
        register(api, module)
        Logger.info("Compiled API #{api.id} on demand")

        {:ok, module,
         %{requires_auth: api.requires_auth, visibility: api.visibility, api_id: api.id}}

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

  defp failure(:timeout, _env), do: {504, "API execution timed out", nil}
  defp failure(:memory_exceeded, _env), do: {503, "API execution exceeded memory limit", nil}

  defp failure({:exception, message}, env),
    do: {500, "API execution failed", HandlerRuntime.sanitize(message, env)}

  defp failure({:runtime, reason}, env),
    do: {500, "API execution failed", reason |> inspect() |> HandlerRuntime.sanitize(env)}

  defp refuse(conn, module, {status, error, detail}) do
    Logger.warning("#{error}: #{inspect(module)} #{detail}")
    body = if detail, do: %{error: error, detail: detail}, else: %{error: error}

    answered =
      conn
      |> Plug.Conn.put_resp_content_type("application/json")
      |> Plug.Conn.send_resp(status, Jason.encode!(body))

    {%{answered | resp_body: Jason.encode!(body)}, detail || error}
  end

  defp handler_error(%{assigns: %{handler_error: detail}}) when is_binary(detail), do: detail

  defp handler_error(%{status: status, resp_body: body}) when status >= 400 and is_binary(body) do
    case Jason.decode(body) do
      {:ok, %{"detail" => detail}} when is_binary(detail) -> detail
      _other -> nil
    end
  end

  defp handler_error(_answered), do: nil

  defp decode(body) do
    case Jason.decode(body || "") do
      {:ok, value} -> value
      {:error, _not_json} -> body
    end
  end
end
