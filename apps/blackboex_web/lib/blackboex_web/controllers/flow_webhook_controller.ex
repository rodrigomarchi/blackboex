defmodule BlackboexWeb.FlowWebhookController do
  @moduledoc """
  The address of a flow, for other systems.

  Starting a flow needs its secret, sent or used to sign the body (`Blackboex.Flows.Webhook`).
  The addresses of an execution have an id that nobody can guess, and need nothing else: the
  flow gives them to whoever continues it.
  """

  use BlackboexWeb, :controller

  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.Flows
  alias BlackboexWeb.Plugs.CacheBodyReader
  alias BlackboexWeb.Plugs.RateLimiter

  require Logger

  @spec execute(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def execute(conn, params) do
    headers = Map.new(conn.req_headers)

    with {:ok, flow} <- fetch_flow(params),
         :ok <- check_secret(conn, flow, headers),
         :ok <- RateLimiter.check_flow_rate(flow.id),
         %{status: "active"} <- flow do
      request = Flows.webhook_request(conn.method, headers, conn.query_params)
      start(conn, flow, %{shared_state: %{"request" => request}})
    else
      {:error, :not_found} ->
        not_found(conn)

      {:error, :not_allowed} ->
        conn |> put_status(401) |> json(%{error: "missing or wrong key or signature"})

      {:error, :rate_limited, seconds} ->
        conn
        |> put_resp_header("retry-after", to_string(seconds))
        |> put_status(429)
        |> json(%{error: "too many calls"})

      %{status: status} ->
        conn |> put_status(422) |> json(%{error: "flow is not active (status: #{status})"})
    end
  end

  defp check_secret(conn, flow, headers) do
    if Flows.webhook_allowed?(flow, headers, CacheBodyReader.get_raw_body(conn)),
      do: :ok,
      else: {:error, :not_allowed}
  end

  defp start(conn, flow, origin) do
    case get_execution_mode(flow) do
      "async" ->
        execute_async(conn, flow, origin)

      _sync ->
        render_outcome(conn, flow, FlowExecutor.execute_sync(flow, conn.body_params, origin))
    end
  end

  defp render_outcome(conn, _flow, {:ok, %{output: _} = outcome}), do: json(conn, outcome)

  defp render_outcome(
         conn,
         flow,
         {:ok, %{halted: true, execution_id: id, event_type: event_type}}
       ) do
    status_url = execution_status_url(flow, id)
    answer = %{status: "halted", execution_id: id, status_url: status_url}

    # Without an event, the flow waits for a person: only an approval continues it
    if event_type,
      do: json(conn, Map.put(answer, :resume_url, "#{status_url}/resume/#{encode(event_type)}")),
      else: json(conn, answer)
  end

  defp render_outcome(conn, flow, {:ok, %{running: true, execution_id: id}}) do
    conn
    |> put_status(202)
    |> json(%{execution_id: id, status_url: execution_status_url(flow, id)})
  end

  defp render_outcome(conn, _flow, {:error, %{error: _} = error}),
    do: conn |> put_status(422) |> json(error)

  defp execute_async(conn, flow, origin) do
    case FlowExecutor.execute_async(flow, conn.body_params, origin) do
      {:ok, %{execution_id: exec_id}} ->
        conn
        |> put_status(202)
        |> json(%{execution_id: exec_id, status_url: execution_status_url(flow, exec_id)})

      {:error, reason} ->
        Logger.warning("Flow async execution failed: #{inspect(reason)}")
        conn |> put_status(500) |> json(%{error: "execution failed"})
    end
  end

  @spec show_execution(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show_execution(conn, %{"execution_id" => execution_id} = params) do
    with {:ok, flow} <- fetch_flow(params),
         {:ok, execution_id} <- Ecto.UUID.cast(execution_id),
         execution when not is_nil(execution) <-
           FlowExecutions.get_execution_for_flow(flow.id, execution_id) do
      conn |> put_status(200) |> json(BlackboexWeb.FlowExecutionJSON.show(execution))
    else
      {:error, :not_found} -> not_found(conn)
      :error -> not_found(conn)
      nil -> not_found(conn)
    end
  end

  @spec resume(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def resume(conn, %{"execution_id" => execution_id, "event_type" => event_type} = params) do
    with {:ok, flow} <- fetch_flow(params),
         {:ok, execution_id} <- Ecto.UUID.cast(execution_id),
         execution when not is_nil(execution) <-
           FlowExecutions.get_execution_for_flow(flow.id, execution_id) do
      case FlowExecutor.resume(execution.id, event_type, conn.body_params) do
        {:error, :not_waiting} ->
          conn |> put_status(404) |> json(%{error: "no halted execution found for this event"})

        outcome ->
          render_outcome(conn, flow, outcome)
      end
    else
      _not_found -> not_found(conn)
    end
  end

  defp get_execution_mode(flow) do
    nodes = flow.definition["nodes"] || []
    start_node = Enum.find(nodes, fn n -> n["type"] == "start" end)
    (start_node && start_node["data"] && start_node["data"]["execution_mode"]) || "sync"
  end

  defp fetch_flow(%{"org_id" => org_id, "project_id" => project_id, "flow_slug" => slug}) do
    with {:ok, org_id} <- Ecto.UUID.cast(org_id),
         {:ok, project_id} <- Ecto.UUID.cast(project_id),
         flow when not is_nil(flow) <- Flows.get_flow_by_public_ref(org_id, project_id, slug) do
      {:ok, flow}
    else
      _ -> {:error, :not_found}
    end
  end

  defp not_found(conn) do
    conn |> put_status(404) |> json(%{error: "not found"})
  end

  defp execution_status_url(flow, execution_id) do
    "/webhooks/flows/#{flow.organization_id}/#{flow.project_id}/#{flow.slug}/executions/#{execution_id}"
  end

  defp encode(segment), do: URI.encode(segment, &URI.char_unreserved?/1)
end
