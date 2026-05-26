defmodule Blackboex.Agent.Session.StreamManager do
  @moduledoc """
  Manages streaming token callbacks and file content accumulation for Agent.Session.
  """

  alias Blackboex.Agent.Session.EventTranslator

  @spec build_token_callback(String.t()) :: (String.t() -> :ok)
  def build_token_callback(run_id) do
    fn token ->
      buffer = Process.get(:stream_buffer, "")
      new_buffer = buffer <> token

      # Accumulate content so file_started/file_completed can keep stream state
      # coherent without writing live ApiFile rows before proposal acceptance.
      accumulated = Process.get(:current_streaming_content, "")
      Process.put(:current_streaming_content, accumulated <> token)

      if String.length(new_buffer) >= 20 or String.contains?(token, "\n") do
        Process.put(:stream_buffer, "")
        current_path = Process.get(:current_streaming_file)

        Phoenix.PubSub.broadcast(
          Blackboex.PubSub,
          "run:#{run_id}",
          {:agent_streaming, %{delta: new_buffer, path: current_path}}
        )
      else
        Process.put(:stream_buffer, new_buffer)
      end

      :ok
    end
  end

  @spec flush_remaining_stream(String.t()) :: :ok
  def flush_remaining_stream(run_id) do
    buffer = Process.get(:stream_buffer, "")

    if buffer != "" do
      Process.put(:stream_buffer, "")
      current_path = Process.get(:current_streaming_file)

      Phoenix.PubSub.broadcast(
        Blackboex.PubSub,
        "run:#{run_id}",
        {:agent_streaming, %{delta: buffer, path: current_path}}
      )
    end

    :ok
  end

  @spec build_broadcast_fn(Blackboex.Agent.Session.t()) :: (term() -> :ok)
  def build_broadcast_fn(state) do
    run_id = state.run_id
    conversation_id = state.conversation_id
    api_id = state.api_id
    organization_id = state.organization_id

    fn event ->
      EventTranslator.translate_pipeline_event(
        event,
        run_id,
        conversation_id,
        api_id,
        organization_id
      )
    end
  end
end
