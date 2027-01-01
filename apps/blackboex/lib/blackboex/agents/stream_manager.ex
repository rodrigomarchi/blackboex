defmodule Blackboex.Agents.StreamManager do
  @moduledoc """
  Generic streaming shell for agent pipelines. Buffers LLM tokens in the process
  dictionary (the chain Task is its own process) and turns them into unified
  `{:agent_delta, %{run_id, kind, delta}}` messages on the topic of the subject.

  The family-specific parsing (e.g. the ```elixir / ~~~json fence state machine)
  lives in the adapter's `parse_stream_chunk/2` + `flush_stream/1`. When an adapter
  does not implement them, tokens stream through verbatim as `kind: :content`.

  `build_token_sink/2` returns a plain `(String.t() -> :ok)` so the existing
  per-family pipelines can use it as their `token_callback` unchanged; `flush_remaining/1`
  keeps the one-arg signature those pipelines already call.
  """

  alias Blackboex.AgentConversations.AgentRun
  alias Blackboex.Agents.Topics

  @adapter_key :agents_stream_adapter
  @state_key :agents_stream_state
  @run_key :agents_stream_run

  @spec build_token_sink(AgentRun.t(), module()) :: (String.t() -> :ok)
  def build_token_sink(%AgentRun{} = run, adapter) when is_atom(adapter) do
    Process.put(@run_key, run)
    Process.put(@adapter_key, adapter)
    Process.put(@state_key, init_state(adapter))

    fn token ->
      handle_token(token)
      :ok
    end
  end

  @spec flush_remaining(Ecto.UUID.t()) :: :ok
  def flush_remaining(_run_id) do
    adapter = Process.get(@adapter_key)

    if adapter && function_exported?(adapter, :flush_stream, 1) do
      {messages, new_state} = adapter.flush_stream(Process.get(@state_key))
      Process.put(@state_key, new_state)
      emit(messages)
    end

    :ok
  end

  @doc "Forgets what was streamed, because another step starts. `doing` says which one, for the person."
  @spec reset(Ecto.UUID.t(), String.t() | nil) :: :ok
  def reset(run_id, doing \\ nil) do
    Process.put(@state_key, init_state(Process.get(@adapter_key)))

    Topics.broadcast(
      Process.get(@run_key),
      {:agent_stream_reset, %{run_id: run_id, doing: doing}}
    )

    :ok
  end

  # `function_exported?/3` does not load the module, so a lazily loaded adapter
  # would look like it has no stream callbacks.
  defp init_state(adapter) do
    if Code.ensure_loaded?(adapter) and function_exported?(adapter, :initial_stream_state, 0),
      do: adapter.initial_stream_state()
  end

  defp handle_token(token) do
    adapter = Process.get(@adapter_key)

    if adapter && function_exported?(adapter, :parse_stream_chunk, 2) do
      {messages, new_state} = adapter.parse_stream_chunk(Process.get(@state_key), token)
      Process.put(@state_key, new_state)
      emit(messages)
    else
      emit([%{kind: :content, delta: token}])
    end
  end

  defp emit(messages) do
    run = Process.get(@run_key)

    for %{kind: kind, delta: delta} <- messages, is_binary(delta) and delta != "" do
      Topics.broadcast(run, {:agent_delta, %{run_id: run.id, kind: kind, delta: delta}})
    end

    :ok
  end
end
