defmodule Blackboex.Telemetry.Events do
  @moduledoc """
  Central telemetry event emission for BlackBoex domain operations.

  All custom telemetry events are emitted through this module, providing
  a single contract that both OpenTelemetry spans and PromEx plugins consume.

  Emissions are wrapped in try/rescue so a faulty telemetry handler
  never crashes the calling business logic.
  """

  require Logger

  @spec emit_api_request(map()) :: :ok
  def emit_api_request(metadata) do
    safe_execute(
      [:blackboex, :api, :request],
      %{duration: metadata.duration_ms},
      %{
        api_id: metadata.api_id,
        method: metadata.method,
        status: metadata.status_code
      }
    )
  end

  @spec emit_llm_call(map()) :: :ok
  def emit_llm_call(metadata) do
    safe_execute(
      [:blackboex, :llm, :call],
      %{
        duration: metadata.duration_ms,
        input_tokens: Map.get(metadata, :input_tokens, 0),
        output_tokens: Map.get(metadata, :output_tokens, 0),
        cache_read_tokens: Map.get(metadata, :cache_read_tokens, 0),
        cache_write_tokens: Map.get(metadata, :cache_write_tokens, 0)
      },
      %{
        provider: metadata.provider,
        model: metadata.model
      }
    )
  end

  @spec emit_compile(map()) :: :ok
  def emit_compile(metadata) do
    safe_execute(
      [:blackboex, :codegen, :compile],
      %{duration: metadata.duration_ms},
      %{
        api_id: metadata.api_id,
        success: metadata.success
      }
    )
  end

  @spec emit_sandbox_execute(map()) :: :ok
  def emit_sandbox_execute(metadata) do
    safe_execute(
      [:blackboex, :sandbox, :execute],
      %{duration: metadata.duration_ms},
      %{
        api_id: Map.get(metadata, :api_id)
      }
    )
  end

  @spec emit_policy_denied(map()) :: :ok
  def emit_policy_denied(metadata) do
    safe_execute(
      [:blackboex, :policy, :denied],
      %{count: 1},
      %{action: metadata.action, user_id: metadata.user_id}
    )
  end

  @spec emit_rate_limit_rejected(map()) :: :ok
  def emit_rate_limit_rejected(metadata) do
    safe_execute(
      [:blackboex, :rate_limit, :rejected],
      %{count: 1},
      %{type: metadata.type, key: metadata.key}
    )
  end

  @spec emit_pool_saturation(map()) :: :ok
  def emit_pool_saturation(metadata) do
    safe_execute(
      [:blackboex, :ecto, :pool_saturation],
      %{queue_time_ms: metadata.queue_time_ms},
      %{}
    )
  end

  @spec safe_execute([atom()], map(), map()) :: :ok
  defp safe_execute(event, measurements, metadata) do
    :telemetry.execute(event, measurements, metadata)
  rescue
    error ->
      Logger.warning(
        "Telemetry emission failed for #{inspect(event)}: #{Exception.message(error)}"
      )

      :ok
  end
end
