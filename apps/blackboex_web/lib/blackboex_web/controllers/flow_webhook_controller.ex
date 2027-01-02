defmodule BlackboexWeb.FlowWebhookController do
  @moduledoc """
  The address of a flow, for other systems.

  Starting a flow needs its secret, sent or used to sign the body (`Blackboex.Flows.Webhook`).
  The addresses of an execution have an id that nobody can guess, and need nothing else: the
  flow gives them to whoever continues it.

  The body is JSON, or a form. In a form, the fields of the Start step say what each text is. One with
  files (`multipart/form-data`) has no signature that we can check, because we read it only after we
  know who sends it, so it needs the secret. A list in JSON arrives in `items`.
  """

  use BlackboexWeb, :controller

  alias Blackboex.Files
  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.Flows
  alias BlackboexWeb.MultipartForm
  alias BlackboexWeb.Plugs.CacheBodyReader
  alias BlackboexWeb.Plugs.RateLimiter

  require Logger

  @spec execute(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def execute(conn, params) do
    headers = Map.new(conn.req_headers)

    with {:ok, flow} <- fetch_flow(params),
         :ok <- check_secret(conn, flow, headers),
         :ok <- RateLimiter.check_flow_rate(flow.id),
         %{status: "active"} <- flow,
         {:ok, input, conn} <- input(conn, flow) do
      request = Flows.webhook_request(conn.method, headers, conn.query_params)
      start(conn, flow, input, %{shared_state: %{"request" => request}})
    else
      {:error, problem} when is_binary(problem) ->
        conn |> put_status(422) |> json(%{error: problem})

      {:error, :not_json} ->
        not_json(conn)

      {:error, :too_large} ->
        too_large(conn)

      {:error, :not_found} ->
        not_found(conn)

      {:error, :not_allowed} ->
        conn |> put_status(401) |> json(%{error: "missing or wrong key or signature"})

      {:error, :rate_limited, seconds} ->
        conn
        |> put_resp_header("retry-after", to_string(seconds))
        |> put_status(429)
        |> json(%{error: "too many calls"})

      %{status: _not_active} ->
        conn |> put_status(422) |> json(%{error: "the flow is not active"})
    end
  end

  defp input(conn, flow) do
    if MultipartForm.form?(conn) do
      with {:ok, form, conn} <- MultipartForm.read(conn),
           {:ok, input} <- Flows.webhook_form(flow, form),
           do: {:ok, input, conn}
    else
      with {:ok, input} <- body(conn, flow, get_req_header(conn, "content-type")),
           {:ok, input} <- FlowExecutions.check_json(input),
           do: {:ok, input, conn}
    end
  end

  defp body(%{body_params: %Plug.Conn.Unfetched{}}, _flow, _type), do: {:error, :not_json}

  # `curl -d` says that a JSON is a form, when nobody writes the header
  defp body(conn, flow, ["application/x-www-form-urlencoded" <> _rest]) do
    if conn
       |> CacheBodyReader.get_raw_body()
       |> String.trim_leading()
       |> String.starts_with?("{"),
       do: {:error, :not_json},
       else: Flows.webhook_form(flow, conn.body_params)
  end

  defp body(%{body_params: %{"_json" => list}}, _flow, _type) when is_list(list),
    do: {:ok, %{"items" => list}}

  defp body(%{body_params: %{"_json" => _value}}, _flow, _type),
    do: {:error, "send an object or a list"}

  defp body(conn, _flow, _type), do: {:ok, conn.body_params}

  @doc "The address that starts or continues a flow, in a browser: it only works with a POST."
  @spec only_post(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def only_post(conn, _params) do
    conn
    |> put_resp_header("allow", "POST")
    |> put_status(405)
    |> json(%{error: "this address only works with a POST, from another system"})
  end

  defp check_secret(conn, flow, headers) do
    headers =
      if MultipartForm.form?(conn), do: Map.take(headers, ["authorization"]), else: headers

    if Flows.webhook_allowed?(flow, headers, CacheBodyReader.get_raw_body(conn)),
      do: :ok,
      else: {:error, :not_allowed}
  end

  # An input that is not right ends in the first step. Who sent it knows at once, also when the
  # flow answers before it runs
  defp start(conn, flow, input, origin) do
    if Flows.waits_for_answer?(flow) or not FlowExecutor.accepts?(flow, input),
      do: render_outcome(conn, flow, FlowExecutor.execute_sync(flow, input, origin)),
      else: execute_async(conn, flow, input, origin)
  end

  defp render_outcome(conn, _flow, {:ok, %{output: _} = outcome}), do: json(conn, outcome)

  defp render_outcome(
         conn,
         flow,
         {:ok, %{halted: true, execution_id: id, event_type: event_type}}
       ) do
    answer = %{status: "halted", execution_id: id, status_url: FlowExecutions.url(flow, id)}

    # Without an event, the flow waits for a person: only an approval continues it
    if event_type,
      do:
        json(conn, Map.put(answer, :resume_url, FlowExecutions.resume_url(flow, id, event_type))),
      else: json(conn, answer)
  end

  defp render_outcome(conn, flow, {:ok, %{running: true, execution_id: id}}) do
    conn
    |> put_status(202)
    |> json(%{execution_id: id, status_url: FlowExecutions.url(flow, id)})
  end

  defp render_outcome(conn, _flow, {:error, %{error: _} = error}),
    do: conn |> put_status(422) |> json(error)

  # The address has something that cannot be saved
  defp render_outcome(conn, _flow, {:error, %Ecto.Changeset{} = changeset}) do
    Logger.warning("Flow execution refused: #{inspect(changeset.errors)}")
    conn |> put_status(422) |> json(%{error: "the request has a value that cannot be saved"})
  end

  defp execute_async(conn, flow, input, origin) do
    case FlowExecutor.execute_async(flow, input, origin) do
      {:ok, %{execution_id: exec_id}} ->
        conn
        |> put_status(202)
        |> json(%{execution_id: exec_id, status_url: FlowExecutions.url(flow, exec_id)})

      {:error, %Ecto.Changeset{}} = refused ->
        render_outcome(conn, flow, refused)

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
      conn |> put_status(200) |> json(BlackboexWeb.FlowExecutionJSON.show(flow, execution))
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
           FlowExecutions.get_execution_for_flow(flow.id, execution_id),
         {:ok, input, conn} <- input(conn, flow) do
      case FlowExecutor.resume(execution.id, event_type, input) do
        {:error, :not_waiting} ->
          conn |> put_status(404) |> json(%{error: "the execution does not wait for this event"})

        outcome ->
          render_outcome(conn, flow, outcome)
      end
    else
      {:error, problem} when is_binary(problem) ->
        conn |> put_status(422) |> json(%{error: problem})

      {:error, :not_json} ->
        not_json(conn)

      {:error, :too_large} ->
        too_large(conn)

      _not_found ->
        not_found(conn)
    end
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

  defp not_json(conn) do
    conn
    |> put_status(415)
    |> json(%{error: "send the body as JSON, with the header content-type: application/json"})
  end

  defp too_large(conn) do
    limit = Files.size_text(Files.max_size())
    conn |> put_status(413) |> json(%{error: "the form is too large: #{limit} at most"})
  end

  defp not_found(conn) do
    conn |> put_status(404) |> json(%{error: "not found"})
  end
end
