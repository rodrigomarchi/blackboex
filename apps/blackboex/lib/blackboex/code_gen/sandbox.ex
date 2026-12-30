defmodule Blackboex.CodeGen.Sandbox do
  @moduledoc """
  Executes compiled modules in an isolated process with resource limits.

  Uses Task.Supervisor.async_nolink to run code in a separate process with
  max_heap_size enforcement and timeout protection. `execute_plug/3` runs the
  module against a `BufferedConnAdapter` and sends the response from the caller.

  The `:env` option holds the project env vars that the code reads with `env/1`, and
  `:project_id` is the project whose tables it uses.
  """

  alias Blackboex.CodeGen.BufferedConnAdapter
  alias Blackboex.CodeGen.HandlerRuntime
  alias Blackboex.CodeGen.HandlerTables
  alias Blackboex.Telemetry.Events

  require OpenTelemetry.Tracer, as: Tracer

  @default_timeout 5_000
  @default_max_heap_size 10_000_000

  @spec execute(module(), map(), keyword()) ::
          {:ok, term()}
          | {:error, :timeout}
          | {:error, :memory_exceeded}
          | {:error, {:runtime, term()}}
          | {:error, {:exception, String.t()}}
  def execute(module, params, opts \\ []) do
    run_sandboxed(fn -> module.call(params) end, opts)
  end

  @spec execute_plug(module(), Plug.Conn.t(), keyword()) ::
          {:ok, Plug.Conn.t()}
          | {:error, :timeout}
          | {:error, :memory_exceeded}
          | {:error, {:runtime, term()}}
          | {:error, {:exception, String.t()}}
  def execute_plug(module, conn, opts \\ []) do
    plug_opts = module.init([])
    buffered = BufferedConnAdapter.wrap(conn)

    with {:ok, result} <- run_sandboxed(fn -> module.call(buffered, plug_opts) end, opts) do
      respond(conn, result)
    end
  end

  # Only the process that owns the request may respond to it, so the buffered
  # response is sent here, in the caller.
  defp respond(conn, %Plug.Conn{state: state} = result) when state in [:set, :sent] do
    sent =
      conn
      |> Map.merge(Map.take(result, [:assigns, :resp_headers, :resp_cookies]))
      # APIs answer JSON. The code cannot make the browser run a page on our own origin.
      |> Plug.Conn.put_resp_content_type("application/json")
      |> Plug.Conn.put_resp_header("x-content-type-options", "nosniff")
      |> Plug.Conn.send_resp(result.status, result.resp_body)

    # Servers drop the body once it is sent; callers log its size and error detail.
    {:ok, %{sent | resp_body: result.resp_body}}
  end

  defp respond(_conn, _result), do: {:error, {:runtime, :no_response}}

  defp run_sandboxed(fun, opts) do
    Tracer.with_span "blackboex.sandbox.execute" do
      start_time = System.monotonic_time(:millisecond)
      timeout = Keyword.get(opts, :timeout, @default_timeout)
      max_heap = Keyword.get(opts, :max_heap_size, @default_max_heap_size)
      env = Keyword.get(opts, :env, %{})

      task =
        Task.Supervisor.async_nolink(
          Blackboex.SandboxTaskSupervisor,
          fn ->
            Process.flag(:max_heap_size, %{size: max_heap, kill: true, error_logger: true})
            HandlerRuntime.put_all(env)
            HandlerTables.put_project(opts[:project_id])

            try do
              {:ok, fun.()}
            rescue
              error ->
                {:exception, Exception.message(error)}
            end
          end
        )

      result =
        case Task.yield(task, timeout) || Task.shutdown(task, :brutal_kill) do
          {:ok, {:ok, result}} ->
            {:ok, result}

          {:ok, {:exception, message}} ->
            {:error, {:exception, message}}

          {:exit, :killed} ->
            {:error, :memory_exceeded}

          {:exit, reason} ->
            {:error, {:runtime, reason}}

          nil ->
            {:error, :timeout}
        end

      duration_ms = System.monotonic_time(:millisecond) - start_time
      api_id = Keyword.get(opts, :api_id)

      Tracer.set_attributes([{"blackboex.api_id", api_id || "unknown"}])

      Events.emit_sandbox_execute(%{duration_ms: duration_ms, api_id: api_id})

      result
    end
  end
end
