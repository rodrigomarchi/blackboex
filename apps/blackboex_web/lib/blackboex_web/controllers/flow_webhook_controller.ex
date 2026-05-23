defmodule BlackboexWeb.FlowWebhookController do
  @moduledoc """
  Controller for processing flow webhook executions.
  Public endpoint — no authentication required.
  """

  use BlackboexWeb, :controller

  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.Flows

  require Logger

  @spec execute(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def execute(conn, params) do
    case fetch_flow(params) do
      {:ok, %{status: status}} when status != "active" ->
        conn |> put_status(422) |> json(%{error: "flow is not active (status: #{status})"})

      {:ok, flow} ->
        input = conn.body_params || %{}
        execution_mode = get_execution_mode(flow)

        case execution_mode do
          "async" -> execute_async(conn, flow, input)
          _sync -> execute_sync(conn, flow, input)
        end

      {:error, :not_found} ->
        not_found(conn)
    end
  end

  defp execute_sync(conn, flow, input) do
    case FlowExecutor.execute_sync(flow, input) do
      {:ok, %{output: output, execution_id: exec_id, duration_ms: dur}} ->
        conn
        |> put_status(200)
        |> json(%{output: output, execution_id: exec_id, duration_ms: dur})

      {:ok, %{halted: true, execution_id: exec_id}} ->
        conn
        |> put_status(200)
        |> json(%{
          status: "halted",
          execution_id: exec_id,
          resume_url: halted_resume_url(flow, exec_id)
        })

      {:error, %{error: error_msg, execution_id: exec_id}} ->
        conn |> put_status(422) |> json(%{error: error_msg, execution_id: exec_id})

      {:error, reason} ->
        Logger.warning("Flow sync execution failed: #{inspect(reason)}")
        conn |> put_status(500) |> json(%{error: "execution failed"})
    end
  end

  defp execute_async(conn, flow, input) do
    case FlowExecutor.execute_async(flow, input) do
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
           FlowExecutions.get_halted_execution_for_flow(flow.id, execution_id, event_type) do
      payload = conn.body_params || %{}
      do_resume(conn, execution, payload)
    else
      {:error, :not_found} ->
        not_found(conn)

      :error ->
        not_found(conn)

      nil ->
        conn |> put_status(404) |> json(%{error: "no halted execution found for this event"})
    end
  end

  defp do_resume(conn, execution, payload) do
    case FlowExecutions.update_execution_status(execution, "running") do
      {:ok, updated} ->
        run_resumed_flow(conn, execution.flow, updated, payload)

      {:error, _} ->
        conn |> put_status(500) |> json(%{error: "failed to resume execution"})
    end
  end

  defp run_resumed_flow(conn, flow, execution, payload) do
    case FlowExecutor.run(flow, payload, execution.id) do
      {:ok, result} ->
        output = extract_output(result)
        fresh = FlowExecutions.get_execution(execution.id)
        duration_ms = compute_duration(fresh)
        FlowExecutions.complete_execution(fresh, wrap_for_db(output), duration_ms)

        conn
        |> put_status(200)
        |> json(%{output: output, execution_id: execution.id, duration_ms: duration_ms})

      {:halted, _} ->
        conn |> put_status(200) |> json(%{status: "halted", execution_id: execution.id})

      {:error, reason} ->
        error_msg = format_error(reason)
        fresh = FlowExecutions.get_execution(execution.id)
        FlowExecutions.fail_execution(fresh, error_msg)
        conn |> put_status(500) |> json(%{error: error_msg, execution_id: execution.id})
    end
  end

  defp extract_output(%{output: output}), do: output
  defp extract_output(result), do: result

  defp wrap_for_db(output) when is_map(output), do: output
  defp wrap_for_db(output), do: %{"value" => output}

  defp compute_duration(%{started_at: %DateTime{} = started_at}),
    do: DateTime.diff(DateTime.utc_now(), started_at, :millisecond)

  defp compute_duration(%{inserted_at: %NaiveDateTime{} = inserted_at}),
    do: NaiveDateTime.diff(DateTime.to_naive(DateTime.utc_now()), inserted_at, :millisecond)

  defp compute_duration(_), do: 0

  defp format_error(%{errors: errors}) when is_list(errors),
    do: errors |> Enum.map(&format_error/1) |> Enum.join("; ")

  defp format_error(%{error: error}), do: format_error(error)
  defp format_error(%{message: msg}) when is_binary(msg), do: msg
  defp format_error(error) when is_binary(error), do: error
  defp format_error(error), do: inspect(error)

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

  defp halted_resume_url(flow, execution_id) do
    event_type =
      case FlowExecutions.get_execution_for_flow(flow.id, execution_id) do
        %{wait_event_type: wait_event_type} when is_binary(wait_event_type) -> wait_event_type
        _ -> "<event_type>"
      end

    "#{execution_status_url(flow, execution_id)}/resume/#{encode_path_segment(event_type)}"
  end

  defp execution_status_url(flow, execution_id) do
    "/webhooks/flows/#{flow.organization_id}/#{flow.project_id}/#{flow.slug}/executions/#{execution_id}"
  end

  defp encode_path_segment(segment) do
    URI.encode(segment, &URI.char_unreserved?/1)
  end
end
