defmodule Blackboex.LLM.StreamHandler do
  @moduledoc """
  Handles streaming LLM responses by spawning a Task that sends
  token events to a caller process (typically a LiveView).

  Events:
  - `{:llm_token, token}` — each streamed token
  - `{:llm_done, full_response}` — complete accumulated response
  - `{:llm_error, reason}` — error during streaming

  Callers pass `:project_id`: the project integration gives the provider and the key.
  """

  alias Blackboex.LLM

  @spec start(pid(), String.t(), keyword()) :: {:ok, pid()}
  def start(caller, prompt, opts) do
    Task.start(fn -> run_stream(caller, prompt, opts) end)
  end

  defp run_stream(caller, prompt, opts) do
    callback = fn token -> send(caller, {:llm_token, token}) end

    opts =
      opts
      |> Keyword.put(:token_callback, callback)
      |> Keyword.put_new(:operation, "stream_handler")

    case LLM.stream_text(prompt, opts) do
      {:ok, %{content: full_response}} ->
        send(caller, {:llm_done, full_response})

      {:error, reason} ->
        send(caller, {:llm_error, reason})
    end
  end
end
